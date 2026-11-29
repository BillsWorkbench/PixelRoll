import SwiftUI
import AppKit

struct DevelopCanvas: NSViewRepresentable {
    let image: CGImage
    let actualPixels: Bool
    let photoID: URL
    var doubleClick: (() -> Void)? = nil
    var crop: PhotoCrop? = nil
    var cropChanged: ((PhotoCrop) -> Void)? = nil
    var sample: ((CGPoint) -> Void)? = nil
    var redEyeRadius: Double? = nil
    var redEyeDraft: RedEyeSpot? = nil
    var changeRedEyeDraft: ((RedEyeSpot) -> Void)? = nil

    func makeNSView(context: Context) -> DevelopScrollView { DevelopScrollView() }
    func updateNSView(_ view: DevelopScrollView, context: Context) {
        view.doubleClick = doubleClick
        view.show(image, photoID: photoID, actualPixels: actualPixels, sample: sample, redEyeRadius: redEyeRadius, redEyeDraft: redEyeDraft, changeRedEyeDraft: changeRedEyeDraft, crop: crop, cropChanged: cropChanged)
    }
}

final class DevelopScrollView: NSScrollView {
    private let picture = PannablePhoto()
    var doubleClick: (() -> Void)? {
        get { picture.doubleClick }
        set { picture.doubleClick = newValue }
    }
    private var bitmap: CGImage?
    private var photoID: URL?
    private var actualPixels = false
    private var recenter = true
    private var wheelZoom: CGFloat = 1

    init() {
        super.init(frame: .zero)
        drawsBackground = true
        backgroundColor = NSColor(white: 0.09, alpha: 1)
        hasHorizontalScroller = true; hasVerticalScroller = true
        autohidesScrollers = true
        documentView = picture
        picture.setAccessibilityLabel("Develop photo. Scroll to zoom and middle-button drag to pan.")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ image: CGImage, photoID: URL, actualPixels: Bool, sample: ((CGPoint) -> Void)?, redEyeRadius: Double?, redEyeDraft: RedEyeSpot? = nil, changeRedEyeDraft: ((RedEyeSpot) -> Void)? = nil, crop: PhotoCrop?, cropChanged: ((PhotoCrop) -> Void)?) {
        picture.sample = sample
        picture.redEyeRadius = redEyeRadius
        picture.redEyeDraft = redEyeDraft
        picture.changeRedEyeDraft = changeRedEyeDraft
        if self.photoID != photoID || self.actualPixels != actualPixels {
            wheelZoom = 1
            recenter = true
        }
        self.photoID = photoID
        picture.crop = crop; picture.cropChanged = cropChanged
        window?.invalidateCursorRects(for: picture)
        if bitmap !== image {
            if bitmap?.width != image.width || bitmap?.height != image.height { recenter = true }
            bitmap = image
            picture.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            picture.imageScaling = .scaleAxesIndependently
        }
        self.actualPixels = actualPixels
        needsLayout = true
    }
    override func scrollWheel(with event: NSEvent) {
        guard bitmap != nil, !picture.photoRect.isEmpty, event.scrollingDeltaY != 0 else {
            super.scrollWheel(with: event)
            return
        }
        // Ignore momentum so a trackpad gesture stops zooming when the user lifts their fingers.
        guard event.momentumPhase.isEmpty else { return }
        let sensitivity = event.hasPreciseScrollingDeltas ? 0.008 : 0.12
        let lowerBound: CGFloat = actualPixels ? 0.25 : 1
        let next = min(12, max(lowerBound, wheelZoom * exp(event.scrollingDeltaY * sensitivity)))
        guard next != wheelZoom else { return }

        let cursor = picture.convert(event.locationInWindow, from: nil)
        let oldRect = picture.photoRect
        let x = min(1, max(0, (cursor.x - oldRect.minX) / oldRect.width))
        let y = min(1, max(0, (cursor.y - oldRect.minY) / oldRect.height))
        wheelZoom = next
        needsLayout = true
        layoutSubtreeIfNeeded()

        let newRect = picture.photoRect
        let movedCursor = picture.convert(event.locationInWindow, from: nil)
        let offset = NSPoint(x: newRect.minX + x * newRect.width - movedCursor.x,
                             y: newRect.minY + y * newRect.height - movedCursor.y)
        let bounds = contentView.bounds.offsetBy(dx: offset.x, dy: offset.y)
        contentView.scroll(to: contentView.constrainBoundsRect(bounds).origin)
        reflectScrolledClipView(contentView)
        picture.updateRedEyePointer(at: event.locationInWindow)
    }

    override func layout() {
        super.layout()
        guard let bitmap else { return }
        let viewport = contentView.bounds.size
        guard viewport.width > 0, viewport.height > 0 else { return }
        let scale = actualPixels ? 1 / (window?.backingScaleFactor ?? 2) :
            min(max(1, viewport.width - 40) / CGFloat(bitmap.width), max(1, viewport.height - 40) / CGFloat(bitmap.height))
        let size = NSSize(width: CGFloat(bitmap.width) * scale * wheelZoom, height: CGFloat(bitmap.height) * scale * wheelZoom)
        let canvas = NSSize(width: max(viewport.width, size.width), height: max(viewport.height, size.height))
        picture.frame = NSRect(origin: .zero, size: canvas)
        // The view draws into a centered rectangle; its document fills even a small image's viewport.
        picture.photoRect = NSRect(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2, width: size.width, height: size.height)
        if recenter {
            contentView.scroll(to: NSPoint(x: max(0, (canvas.width - viewport.width) / 2), y: max(0, (canvas.height - viewport.height) / 2)))
            reflectScrolledClipView(contentView)
            recenter = false
        }
        window?.invalidateCursorRects(for: picture)
        picture.needsDisplay = true
    }
}

final class PannablePhoto: NSImageView {
    var photoRect = NSRect.zero
    var doubleClick: (() -> Void)?
    var sample: ((CGPoint) -> Void)?
    var redEyeRadius: Double? {
        didSet {
            guard oldValue != redEyeRadius else { return }
            updateRedEyePointer(at: window?.mouseLocationOutsideOfEventStream)
        }
    }
    var redEyeDraft: RedEyeSpot?
    var changeRedEyeDraft: ((RedEyeSpot) -> Void)?
    private var pointer: NSPoint?
    private var pointerTracking: NSTrackingArea?
    private lazy var transparentCursor = NSCursor(
        image: NSImage(size: NSSize(width: 1, height: 1), flipped: false) { _ in true },
        hotSpot: .zero
    )
    var crop: PhotoCrop?
    var cropChanged: ((PhotoCrop) -> Void)?
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .high
        image?.draw(in: photoRect, from: .zero, operation: .sourceOver, fraction: 1)
        let center = redEyeDraft.map(pupilCenter) ?? pointer
        if let center, let radius = redEyeDraft?.radius ?? redEyeRadius, redEyeDraft != nil || photoRect.contains(center) {
            let size = radius * min(photoRect.width, photoRect.height)
            let ring = NSBezierPath(ovalIn: NSRect(x: center.x - size, y: center.y - size,
                                                   width: 2 * size, height: 2 * size))
            NSColor.black.setStroke()
            ring.lineWidth = 3
            ring.stroke()
            NSColor.white.setStroke()
            ring.lineWidth = 1
            ring.stroke()
            if redEyeDraft != nil {
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x + size - 3, y: center.y - 3, width: 6, height: 6)).fill()
            }
        }
        if let crop {
            let rect = cropRect(crop)
            let shade = NSBezierPath(rect: photoRect); shade.append(NSBezierPath(rect: rect)); shade.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.6).setFill(); shade.fill()
            NSColor.white.setStroke(); let border = NSBezierPath(rect: rect); border.lineWidth = 1; border.stroke()
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: rect).addClip()
            let grid = NSBezierPath()
            for index in 1...5 {
                let fraction = Double(index)/6
                grid.move(to: NSPoint(x: rect.minX+rect.width*fraction, y: rect.minY)); grid.line(to: NSPoint(x: rect.minX+rect.width*fraction, y: rect.maxY))
                grid.move(to: NSPoint(x: rect.minX, y: rect.minY+rect.height*fraction)); grid.line(to: NSPoint(x: rect.maxX, y: rect.minY+rect.height*fraction))
            }
            NSColor.white.withAlphaComponent(0.5).setStroke(); grid.lineWidth = 0.5; grid.stroke()
            NSGraphicsContext.restoreGraphicsState()
            for corner in PhotoCrop.Corner.allCases {
                let point = cornerPoint(corner, rect: rect)
                let handle = NSBezierPath(roundedRect: NSRect(x: point.x-4, y: point.y-4, width: 8, height: 8), xRadius: 1, yRadius: 1)
                NSColor.white.setFill(); handle.fill(); NSColor.black.setStroke(); handle.lineWidth = 0.5; handle.stroke()
            }
        }
    }
    private func cropRect(_ crop: PhotoCrop) -> NSRect {
        NSRect(x: photoRect.minX+crop.x*photoRect.width, y: photoRect.minY+(1-crop.y-crop.height)*photoRect.height,
               width: crop.width*photoRect.width, height: crop.height*photoRect.height)
    }
    private func cornerPoint(_ corner: PhotoCrop.Corner, rect: NSRect) -> NSPoint {
        NSPoint(x: corner.right ? rect.maxX : rect.minX, y: corner.bottom ? rect.minY : rect.maxY)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area)
        pointerTracking = area
    }

    override func mouseEntered(with event: NSEvent) { updateRedEyePointer(at: event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { updateRedEyePointer(at: event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { updateRedEyePointer(at: nil) }

    func updateRedEyePointer(at windowPoint: NSPoint?) {
        let next = windowPoint.map { convert($0, from: nil) }.flatMap { visibleRect.contains($0) ? $0 : nil }
        let updated = redEyeRadius == nil ? nil : next
        if updated != pointer {
            pointer = updated
            needsDisplay = true
        }
    }

    override func resetCursorRects() {
        if redEyeRadius != nil && redEyeDraft == nil {
            let visiblePhoto = photoRect.intersection(visibleRect)
            if !visiblePhoto.isEmpty { addCursorRect(visiblePhoto, cursor: transparentCursor) }
        } else {
            addCursorRect(bounds, cursor: redEyeDraft != nil ? .arrow : (crop != nil || sample != nil ? .crosshair : .openHand))
        }
    }
    private func pupilCenter(_ spot: RedEyeSpot) -> NSPoint {
        NSPoint(x: photoRect.minX + spot.x * photoRect.width, y: photoRect.minY + spot.y * photoRect.height)
    }

    private func dragPupil(_ spot: RedEyeSpot, from event: NSEvent) {
        let extent = min(photoRect.width, photoRect.height)
        guard extent > 0, let changeRedEyeDraft else { return }
        let start = convert(event.locationInWindow, from: nil)
        let center = pupilCenter(spot)
        let distance = hypot(start.x - center.x, start.y - center.y)
        let radius = spot.radius * extent
        let tolerance = min(7, radius * 0.4)
        guard distance <= radius + tolerance else { return }
        let resizing = distance >= radius - tolerance
        var updated = spot
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            let cursor = convert(next.locationInWindow, from: nil)
            if resizing {
                let delta = hypot(cursor.x - center.x, cursor.y - center.y) - distance
                updated.radius = min(0.08, max(0.002, (radius + delta) / extent))
            } else {
                updated.x = min(1, max(0, spot.x + (cursor.x - start.x) / photoRect.width))
                updated.y = min(1, max(0, spot.y + (cursor.y - start.y) / photoRect.height))
            }
            redEyeDraft = updated
            needsDisplay = true
            displayIfNeeded()
        }
        if updated != spot { changeRedEyeDraft(updated) }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let doubleClick {
            doubleClick()
            return
        }
        if let redEyeDraft {
            dragPupil(redEyeDraft, from: event)
            return
        }
        if let crop, let cropChanged {
            let start = convert(event.locationInWindow, from: nil), rect = cropRect(crop)
            let corner = PhotoCrop.Corner.allCases.min { a,b in
                let p = cornerPoint(a, rect: rect), q = cornerPoint(b, rect: rect)
                return hypot(p.x-start.x,p.y-start.y) < hypot(q.x-start.x,q.y-start.y)
            }!
            let handle = cornerPoint(corner, rect: rect)
            let resizing = hypot(handle.x-start.x,handle.y-start.y) <= 16
            guard resizing || rect.contains(start), photoRect.width > 0, photoRect.height > 0 else { return }
            while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if next.type == .leftMouseUp { break }
                let point = convert(next.locationInWindow, from: nil)
                let dx = (point.x-start.x)/photoRect.width, dy = -(point.y-start.y)/photoRect.height
                let changed = resizing ? crop.resized(corner, dx: dx, dy: dy, sourceAspect: photoRect.width/photoRect.height) : crop.moved(dx: dx, dy: dy)
                self.crop = changed; needsDisplay = true; cropChanged(changed)
            }
            return
        }
        if let sample {
            let location = convert(event.locationInWindow, from: nil)
            guard photoRect.contains(location) else { return }
            sample(CGPoint(x: (location.x - photoRect.minX)/photoRect.width, y: (location.y - photoRect.minY)/photoRect.height))
            return
        }
        guard redEyeRadius == nil else { return }
        pan(from: event, dragging: .leftMouseDragged, ending: .leftMouseUp)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseDown(with: event)
            return
        }
        pan(from: event, dragging: .otherMouseDragged, ending: .otherMouseUp)
    }

    private func pan(from event: NSEvent, dragging: NSEvent.EventType, ending: NSEvent.EventType) {
        guard let scroll = enclosingScrollView else { return }
        let start = event.locationInWindow
        let origin = scroll.contentView.bounds.origin
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }
        let mask = NSEvent.EventTypeMask(rawValue: (1 << dragging.rawValue) | (1 << ending.rawValue))
        while let next = window?.nextEvent(matching: mask) {
            guard next.buttonNumber == event.buttonNumber else {
                window?.sendEvent(next)
                continue
            }
            if next.type == ending { break }
            let delta = next.locationInWindow
            let proposed = NSPoint(x: origin.x - (delta.x - start.x), y: origin.y - (delta.y - start.y))
            let clip = scroll.contentView
            clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: proposed, size: clip.bounds.size)).origin)
            scroll.reflectScrolledClipView(clip)
            updateRedEyePointer(at: next.locationInWindow)
        }
    }
}
