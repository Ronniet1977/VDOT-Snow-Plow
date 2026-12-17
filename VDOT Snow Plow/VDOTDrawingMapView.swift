import SwiftUI
import MapKit

struct VDOTDrawingStroke: Identifiable {
    let id = UUID()
    var coordinates: [CLLocationCoordinate2D]
}

struct VDOTDrawingMapView: UIViewRepresentable {
    
    let routes: [VDOTSnowRoute]
    let mapNumber: String
    let sharedDrawings:
        [SharedMapDrawing]
    var drawingRole: AppUserRole? = nil
    var redrawID: UUID? = nil
    
    @Binding var drawingEnabled: Bool
    @Binding var strokes: [VDOTDrawingStroke]
    
    func makeCoordinator() -> Coordinator {
        Coordinator(
            drawingEnabled: $drawingEnabled,
            strokes: $strokes
        )
    }
    
    func makeUIView(
        context: Context
    ) -> MKMapView {
        
        let mapView = MKMapView()
        
        mapView.delegate =
        context.coordinator
        
        context.coordinator.mapView =
        mapView
        
        let pan =
        UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(
                Coordinator.handleDrawingPan(_:)
            )
        )
        
        pan.maximumNumberOfTouches = 1
        
        context.coordinator.drawingGesture =
        pan
        
        mapView.addGestureRecognizer(
            pan
        )
        
        return mapView
    }
    
    func updateUIView(
        _ mapView: MKMapView,
        context: Context
    ) {
        
        context.coordinator.drawingEnabled =
        $drawingEnabled
        
        context.coordinator.strokes =
        $strokes
        
        if drawingEnabled {
            
            mapView.isScrollEnabled = false
            mapView.isZoomEnabled = false
            mapView.isRotateEnabled = false
            mapView.isPitchEnabled = false
            
        } else {
            
            mapView.isScrollEnabled = true
            mapView.isZoomEnabled = true
            mapView.isRotateEnabled = true
            mapView.isPitchEnabled = true
        }
        
        let coordinator = context.coordinator
        let mapChanged = coordinator.lastMapNumber != mapNumber
        let routeOverlays = routes.flatMap { $0.polylines }
        let routeIDs = routeOverlays.map { ObjectIdentifier($0) }
        let routesChanged = mapChanged || coordinator.routeIDs != routeIDs

        // Keep route overlays in place while drawing data refreshes. Removing every
        // overlay on every SwiftUI update can leave MapKit waiting for camera movement.
        if routesChanged {
            mapView.removeOverlays(coordinator.routeOverlays)
            mapView.addOverlays(routeOverlays, level: .aboveRoads)
            coordinator.routeOverlays = routeOverlays
            coordinator.routeIDs = routeIDs
        }

        let visibleSharedDrawings = sharedDrawings.filter { $0.mapNumber == mapNumber }
        let strokeCoordinates = strokes.map { stroke in
            stroke.coordinates.map { SavedCoordinate($0) }
        }
        let drawingsChanged = mapChanged ||
            coordinator.sharedDrawingSnapshot != visibleSharedDrawings ||
            coordinator.localDrawingSnapshot != strokeCoordinates ||
            coordinator.lastDrawingRole != drawingRole

        if drawingsChanged {
            mapView.removeOverlays(coordinator.drawingOverlays)
            var drawingOverlays: [MKPolyline] = []

            for stroke in strokes {

                guard
                    stroke.coordinates.count > 1
                else {
                    continue
                }

                let polyline =
                MKPolyline(
                    coordinates:
                        stroke.coordinates,
                    count:
                        stroke.coordinates.count
                )

                // Match temporary unsynced strokes to their workflow color.
                switch drawingRole {
                case .supervisor:
                    polyline.title = "SHARED_SUPERVISOR"
                case .admin:
                    polyline.title = "SHARED_ADMIN"
                case .driver, nil:
                    polyline.title = "USER_DRAWING"
                }

                drawingOverlays.append(polyline)
            }

            for drawing in visibleSharedDrawings {

                let coordinates =
                    drawing.coordinates
                        .map {
                            $0.coordinate
                        }

                guard coordinates.count > 1
                else {
                    continue
                }

                let polyline =
                    MKPolyline(
                        coordinates:
                            coordinates,
                        count:
                            coordinates.count
                    )

                switch drawing.createdByRole {

                case .driver:
                    polyline.title =
                        "SHARED_DRIVER"

                case .supervisor:
                    polyline.title =
                        "SHARED_SUPERVISOR"

                case .admin:
                    polyline.title =
                        "SHARED_ADMIN"
                }

                drawingOverlays.append(polyline)
            }

            mapView.addOverlays(drawingOverlays, level: .aboveLabels)
            coordinator.drawingOverlays = drawingOverlays
            coordinator.sharedDrawingSnapshot = visibleSharedDrawings
            coordinator.localDrawingSnapshot = strokeCoordinates
            coordinator.lastDrawingRole = drawingRole
        }

        if mapChanged {
            
            context.coordinator.lastMapNumber =
            mapNumber
            
            context.coordinator.hasZoomed =
            false
        }
        
        if context.coordinator.hasZoomed == false,
           routeOverlays.isEmpty == false {
            
            let mapRect =
            routeOverlays.reduce(
                MKMapRect.null
            ) {
                $0.union(
                    $1.boundingMapRect
                )
            }
            
            mapView.setVisibleMapRect(
                mapRect,
                edgePadding:
                    UIEdgeInsets(
                        top: 60,
                        left: 40,
                        bottom: 60,
                        right: 40
                    ),
                animated: false
            )
            
            context.coordinator.hasZoomed =
            true
        }

        let appearedAgain = coordinator.lastRedrawID != redrawID
        coordinator.lastRedrawID = redrawID
        if routesChanged || drawingsChanged || appearedAgain {
            coordinator.requestOverlayRedraw(on: mapView)
        }
    }
    
    final class Coordinator:
        NSObject,
        MKMapViewDelegate {
        
        weak var mapView: MKMapView?
        
        var lastMapNumber = ""
        
        var drawingEnabled:
        Binding<Bool>
        
        var strokes:
        Binding<[VDOTDrawingStroke]>
        
        var drawingGesture:
        UIPanGestureRecognizer?
        
        var activeCoordinates:
        [CLLocationCoordinate2D] = []
        
        var hasZoomed = false

        var routeIDs: [ObjectIdentifier] = []
        var routeOverlays: [MKPolyline] = []
        var drawingOverlays: [MKPolyline] = []
        var sharedDrawingSnapshot: [SharedMapDrawing] = []
        var localDrawingSnapshot: [[SavedCoordinate]] = []
        var lastDrawingRole: AppUserRole?
        var lastRedrawID: UUID?
        private var redrawScheduled = false
        private var needsRedrawAfterRender = false

        // A redraw after SwiftUI commits its update handles newly attached renderers.
        // Request one additional invalidation after MapKit completes rendering, without
        // changing the visible region or creating an endless redraw loop.
        func requestOverlayRedraw(on mapView: MKMapView) {
            needsRedrawAfterRender = true
            guard !redrawScheduled else { return }
            redrawScheduled = true
            DispatchQueue.main.async { [weak self, weak mapView] in
                guard let self, let mapView else { return }
                self.redrawScheduled = false
                self.invalidateDrawingRenderers(on: mapView)
            }
        }

        private func invalidateDrawingRenderers(on mapView: MKMapView) {
            for overlay in drawingOverlays {
                mapView.renderer(for: overlay)?.setNeedsDisplay()
            }
            mapView.setNeedsDisplay()
        }

        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard fullyRendered, needsRedrawAfterRender else { return }
            needsRedrawAfterRender = false
            invalidateDrawingRenderers(on: mapView)
        }

        init(
            drawingEnabled: Binding<Bool>,
            strokes:
            Binding<[VDOTDrawingStroke]>
        ) {
            
            self.drawingEnabled =
            drawingEnabled
            
            self.strokes =
            strokes
        }
        
        @objc
        func handleDrawingPan(
            _ gesture:
            UIPanGestureRecognizer
        ) {
            
            guard
                drawingEnabled.wrappedValue,
                let mapView
            else {
                return
            }
            
            let point =
            gesture.location(
                in: mapView
            )
            
            let coordinate =
            mapView.convert(
                point,
                toCoordinateFrom:
                    mapView
            )
            
            switch gesture.state {
                
            case .began:
                
                activeCoordinates = [
                    coordinate
                ]
                
            case .changed:
                
                activeCoordinates.append(
                    coordinate
                )
                
            case .ended,
                    .cancelled:
                
                activeCoordinates.append(
                    coordinate
                )
                
                if activeCoordinates.count > 1 {
                    
                    strokes.wrappedValue.append(
                        VDOTDrawingStroke(
                            coordinates:
                                activeCoordinates
                        )
                    )
                    
                    NotificationCenter.default.post(
                        name: .vdotDrawingChanged,
                        object: nil
                    )
                }
                
                activeCoordinates = []
                
            default:
                
                break
            }
        }
        
        func mapView(
            _ mapView: MKMapView,
            rendererFor overlay:
            MKOverlay
        ) -> MKOverlayRenderer {
            
            guard
                let polyline =
                    overlay as? MKPolyline
            else {
                return MKOverlayRenderer(
                    overlay: overlay
                )
            }
            
            let renderer =
            MKPolylineRenderer(
                polyline: polyline
            )
            
            switch polyline.title {

            case "USER_DRAWING",
                 "SHARED_DRIVER":

                renderer.strokeColor =
                    .systemRed

            case "SHARED_SUPERVISOR":

                renderer.strokeColor =
                    .systemOrange

            case "SHARED_ADMIN":

                renderer.strokeColor =
                    .systemPurple

            default:

                renderer.strokeColor =
                    .systemBlue
            }

            if polyline.title ==
                "USER_DRAWING" ||
                polyline.title ==
                "SHARED_DRIVER" ||
                polyline.title ==
                "SHARED_SUPERVISOR" ||
                polyline.title ==
                "SHARED_ADMIN" {

                renderer.lineWidth =
                    7

                renderer.lineCap =
                    .round

                renderer.lineJoin =
                    .round

            } else {

                renderer.lineWidth =
                    5

                renderer.alpha =
                    0.9
            }
            
            return renderer
        }
    }
}

extension Notification.Name {
    
    static let vdotDrawingChanged =
    Notification.Name(
        "vdotDrawingChanged"
    )
}
