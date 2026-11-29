import SwiftUI
import MapKit

struct LibraryMapView: View {
    @ObservedObject var library: LibraryModel
    let root: URL
    let focus: URL?
    let open: (PhotoFile) -> Void

    @State private var embedded: [URL: PhotoCoordinates] = [:]
    @State private var position: MapCameraPosition = .automatic
    @State private var mapWidth = MKMapSize.world.width
    @State private var satellite = false
    @State private var activePin: [URL] = []
    @State private var editing: URL?
    @State private var pending: PhotoCoordinates?
    @State private var loading = true

    private struct Cell: Hashable { let x: Int; let y: Int }
    private struct Pin: Identifiable {
        let photos: [PhotoFile]
        let coordinate: CLLocationCoordinate2D
        var id: URL { photos[0].id }
    }

    private var photos: [PhotoFile] { library.photos.filter { !$0.isVideo } }
    private var selected: PhotoFile? { photos.first { $0.id == library.selection.id } }
    private var shownThumbnails: [PhotoFile] {
        let ids = Set(activePin)
        return photos.filter { ids.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            mapControls
            Divider()
            GeometryReader { geometry in
                let pins = groupedPins(viewWidth: geometry.size.width)
                MapReader { proxy in
                    Map(position: $position, interactionModes: [.pan, .zoom]) {
                        if editing == nil {
                            ForEach(pins) { pin in
                                Annotation("", coordinate: pin.coordinate) {
                                    Button {
                                        activePin = pin.photos.map(\.id)
                                        if pin.photos.count == 1 { library.selection.id = pin.photos[0].id }
                                    } label: {
                                        if pin.photos.count == 1 {
                                            Image(systemName: "mappin.circle.fill").font(.title2)
                                        } else {
                                            Text(pin.photos.count, format: .number).font(.caption.bold())
                                                .padding(7)
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .clipShape(Circle())
                                    .help(pin.photos.count == 1 ? pin.photos[0].url.lastPathComponent : "\(pin.photos.count) photos")
                                }
                            }
                        }
                        if let pending {
                            Annotation("Location", coordinate: coordinate(pending)) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.system(size: 30)).foregroundStyle(.orange)
                                    .padding(6).background(.regularMaterial, in: Circle())
                                    .gesture(DragGesture(coordinateSpace: .named("libraryMap")).onChanged { change in
                                        place(at: change.location, using: proxy)
                                    })
                            }
                        }
                    }
                    .mapStyle(satellite ? .imagery : .standard)
                    .onMapCameraChange(frequency: .onEnd) { mapWidth = $0.rect.size.width }
                    .onTapGesture { point in place(at: point, using: proxy) }
                    .coordinateSpace(name: "libraryMap")
                }
            }
            if !shownThumbnails.isEmpty && editing == nil {
                Divider()
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(shownThumbnails) { photo in
                            Button { open(photo) } label: {
                                PhotoCell(photo: photo, root: root, selected: photo.id == library.selection.id,
                                          height: 72, notes: library.draft(for: photo.id), cacheEpoch: library.thumbnailEpoch)
                                    .frame(width: 112)
                            }.buttonStyle(.plain)
                        }
                    }.padding(8)
                }.frame(height: 115)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: photos) {
            loading = true
            let found = await PhotoLocationIndex.shared.locations(for: photos, root: root)
            guard !Task.isCancelled else { return }
            embedded = found
            loading = false
            fitMap()
        }
        .onChange(of: selected?.id) { _, id in
            if let editing, editing != id { cancelLocation() }
        }
    }

    private var mapControls: some View {
        HStack(spacing: 10) {
            Toggle("Satellite", isOn: $satellite).toggleStyle(.button)
            Button("Fit Photos", systemImage: "arrow.up.left.and.arrow.down.right") { fitMap(useFocus: false) }
                .disabled(editing != nil)
            Spacer(minLength: 4)
            if let editing {
                Text(pending.map { String(format: "%.5f, %.5f", $0.latitude, $0.longitude) } ?? "Click the map to place a pin.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Cancel", action: cancelLocation)
                Button("Save Location") {
                    guard let pending else { return }
                    library.setPhotoLocation(pending, for: editing)
                    activePin = [editing]
                    cancelLocation()
                }
                .disabled(pending == nil || library.noteErrors[editing] != nil || library.isManagingKeywords)
                .buttonStyle(.borderedProminent)
            } else if let selected {
                Text(selected.url.lastPathComponent).lineLimit(1).foregroundStyle(.secondary)
                Button(location(for: selected) == nil ? "Set Location" : "Change Location", systemImage: "mappin") {
                    editing = selected.id
                    pending = location(for: selected)
                    if let pending { center(on: pending) }
                }
                .disabled(library.noteErrors[selected.id] != nil || library.isManagingKeywords)
                if library.draft(for: selected.id).locationOverride != nil {
                    Button("Reset Location") { library.setPhotoLocation(nil, for: selected.id) }
                        .disabled(library.noteErrors[selected.id] != nil || library.isManagingKeywords)
                }
            } else {
                Text(loading ? "Finding locations…" : "Select a photo to set its location.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(8)
    }

    private func location(for photo: PhotoFile) -> PhotoCoordinates? {
        library.draft(for: photo.id).locationOverride ?? embedded[photo.id]
    }

    private func coordinate(_ value: PhotoCoordinates) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: value.latitude, longitude: value.longitude)
    }

    private func place(at point: CGPoint, using proxy: MapProxy) {
        guard editing != nil, let value = proxy.convert(point, from: .named("libraryMap")) else { return }
        let location = PhotoCoordinates(latitude: value.latitude, longitude: value.longitude)
        if location.valid { pending = location }
    }

    private func cancelLocation() {
        editing = nil
        pending = nil
    }

    private func center(on value: PhotoCoordinates) {
        position = .region(MKCoordinateRegion(center: coordinate(value), latitudinalMeters: 1_500, longitudinalMeters: 1_500))
    }

    private func fitMap(useFocus: Bool = true) {
        if useFocus, let focus, let photo = photos.first(where: { $0.id == focus }), let value = location(for: photo) {
            activePin = [focus]
            center(on: value)
            return
        }
        let locations = photos.compactMap(location)
        guard let first = locations.first else { position = .automatic; return }
        if locations.allSatisfy({ $0 == first }) { center(on: first); return }
        let bounds = locations.reduce(MKMapRect.null) { bounds, location in
            let point = MKMapPoint(coordinate(location))
            return bounds.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
        }
        let margin = max(500, max(bounds.width, bounds.height) * 0.12)
        position = .rect(bounds.insetBy(dx: -margin, dy: -margin))
    }

    private func groupedPins(viewWidth: CGFloat) -> [Pin] {
        let cellSize = max(1, mapWidth * 42 / max(1, viewWidth))
        var grouped: [Cell: [(PhotoFile, MKMapPoint)]] = [:]
        for photo in photos {
            guard let location = location(for: photo) else { continue }
            let point = MKMapPoint(coordinate(location))
            let cell = Cell(x: Int(floor(point.x / cellSize)), y: Int(floor(point.y / cellSize)))
            grouped[cell, default: []].append((photo, point))
        }
        return grouped.values.map { items in
            let x = items.reduce(0.0) { $0 + $1.1.x } / Double(items.count)
            let y = items.reduce(0.0) { $0 + $1.1.y } / Double(items.count)
            return Pin(photos: items.map(\.0), coordinate: MKMapPoint(x: x, y: y).coordinate)
        }
    }
}
