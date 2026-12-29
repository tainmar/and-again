import AndAgainKit
import SwiftUI
import UIKit

/// One photo over the whole screen, uncropped. Zoom with a pinch or a double tap, swipe sideways for the
/// others in the order of the grid, swipe down to close, tap to hide the date.
struct PhotoViewer: View {
    let track: Track
    /// Takes the viewer away at once: it has faded out by then.
    let remove: () -> Void
    @Environment(AppModel.self) private var model
    @State private var state: PhotoViewerState
    @State private var isShown = false

    init(photo: Photo, in track: Track, remove: @escaping () -> Void) {
        self.track = track
        self.remove = remove
        _state = State(initialValue: PhotoViewerState(current: photo.id))
    }

    /// Newest first, like the grid.
    private var photos: [Photo] { (model.photos[track.id] ?? []).reversed() }
    private var current: Photo? { photos.first { $0.id == state.current } }

    var body: some View {
        ZStack(alignment: .top) {
            Color.coal.opacity(1 - min(state.drag / 400, 1)).ignoresSafeArea()
            PhotoPager(ids: photos.map(\.id), state: state, drop: drop) { id in
                PhotoPage(id: id, track: track, model: model, state: state, turn: turn, close: close)
            }
            .offset(y: state.drag)
            .ignoresSafeArea()
            if state.showsBar, let current { bar(for: current).opacity(state.drag > 0 ? 0 : 1) }
        }
        .foregroundStyle(Color.chalk)
        .environment(\.colorScheme, .dark)
        .opacity(isShown ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { isShown = true } }
        .statusBarHidden()
        .presentationBackground(.clear)
        .accessibilityAction(.escape, close)
        // Deleted meanwhile, by someone else or on another phone...
        .onChange(of: current == nil) { _, isGone in if isGone { close() } }
        // A reminder was tapped. The camera can't open while something else covers the screen.
        .onChange(of: model.camera != nil) { _, isWanted in if isWanted { remove() } }
    }

    private func bar(for photo: Photo) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title(of: photo)).font(.strong)
                if let uploader = model.uploaderName(of: photo, in: track) {
                    Text("Added by \(uploader)").font(.small)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.tile)
            .accessibilityLabel("Close")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(Color.coal.opacity(0.7).ignoresSafeArea())
    }

    private func title(of photo: Photo) -> String {
        guard photos.contains(where: { $0.takenOn == photo.takenOn && $0.id != photo.id }) else { return photo.takenOn.text }
        return "\(photo.takenOn.text), \(photo.capturedAt.formatted(date: .omitted, time: .shortened))"
    }

    /// For VoiceOver, where a swipe does something else.
    private func turn(_ step: Int) {
        guard let index = photos.firstIndex(where: { $0.id == state.current }), photos.indices.contains(index + step) else { return }
        state.current = photos[index + step].id
    }

    /// The photo was let go after a swipe down: it falls off the screen, or goes back.
    private func drop(closes: Bool, height: CGFloat) {
        withAnimation(.easeOut(duration: 0.2)) {
            state.drag = closes ? height : 0
        } completion: {
            if closes { remove() }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.2)) { isShown = false } completion: { remove() }
    }
}

@MainActor
@Observable
private final class PhotoViewerState {
    var current: UUID
    var isZoomed = false
    var showsBar = true
    /// How far down the photo has been pulled.
    var drag: CGFloat = 0

    init(current: UUID) { self.current = current }
}

private struct PhotoPage: View {
    let id: UUID
    let track: Track
    let model: AppModel
    let state: PhotoViewerState
    let turn: (Int) -> Void
    let close: () -> Void
    @State private var image: UIImage?
    @State private var problem: LocalizedStringKey?
    @State private var attempt = 0

    private var isCurrent: Bool { state.current == id }
    private var photo: Photo? { model.photos[track.id]?.first { $0.id == id } }

    var body: some View {
        ZStack {
            if let image {
                ZoomableImage(image: image, isCurrent: isCurrent, tap: { state.showsBar.toggle() }) { state.isZoomed = $0 }
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(photo?.takenOn.text ?? "")
                    .accessibilityAdjustableAction { turn($0 == .increment ? 1 : -1) }
                    .accessibilityAction(.escape, close)
            } else if let problem {
                VStack(spacing: 16) {
                    Text(problem).font(.text).multilineTextAlignment(.center)
                    Button("Try again") { attempt += 1 }.font(.strong).underline()
                }
                .padding(24)
            } else {
                ProgressView().tint(.chalk)
            }
        }
        .foregroundStyle(Color.chalk)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .task(id: Load(isCurrent: isCurrent, attempt: attempt)) { await load() }
    }

    /// First the copy on this phone, then the original, which can take a while to arrive. Only for the page
    /// being looked at: originals are big.
    private func load() async {
        guard let photo else { return }
        problem = nil
        let copy = await model.frame(for: photo, in: track)
        guard !Task.isCancelled else { return }
        if let copy { image = copy }
        guard isCurrent else { return }
        do {
            if let original = try await model.original(for: photo, in: track) {
                if !Task.isCancelled { image = original }
            } else if copy == nil {
                problem = "This photo is no longer in its storage."
            }
        } catch {
            if copy == nil && !Task.isCancelled { problem = "This photo can’t be loaded right now." }
        }
    }

    private struct Load: Equatable {
        let isCurrent: Bool
        let attempt: Int
    }
}

/// UIKit's pager makes only the pages around the current one, however many photos there are.
private struct PhotoPager: UIViewControllerRepresentable {
    let ids: [UUID]
    let state: PhotoViewerState
    let drop: (_ closes: Bool, _ height: CGFloat) -> Void
    let page: (UUID) -> PhotoPage

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 20])
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .clear
        pager.setViewControllers([context.coordinator.controller(for: state.current)], direction: .forward, animated: false)

        let pull = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pull))
        pull.maximumNumberOfTouches = 1
        pull.delegate = context.coordinator
        pager.view.addGestureRecognizer(pull)
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        let hasChanged = coordinator.parent.ids != ids
        coordinator.parent = self
        if hasChanged {
            // The pager remembers the neighbours it was given...
            pager.dataSource = nil
            pager.dataSource = coordinator
        }
        if (pager.viewControllers?.first as? Page)?.id != state.current {
            pager.setViewControllers([coordinator.controller(for: state.current)], direction: .forward, animated: false)
        }
    }

    final class Page: UIHostingController<PhotoPage> {
        let id: UUID

        init(id: UUID, content: PhotoPage) {
            self.id = id
            super.init(rootView: content)
            view.backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        var parent: PhotoPager

        init(_ parent: PhotoPager) { self.parent = parent }

        func controller(for id: UUID) -> Page { Page(id: id, content: parent.page(id)) }

        private func neighbour(of controller: UIViewController, step: Int) -> UIViewController? {
            guard let page = controller as? Page, let index = parent.ids.firstIndex(of: page.id),
                  parent.ids.indices.contains(index + step)
            else { return nil }
            return self.controller(for: parent.ids[index + step])
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerBefore controller: UIViewController) -> UIViewController? {
            neighbour(of: controller, step: -1)
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerAfter controller: UIViewController) -> UIViewController? {
            neighbour(of: controller, step: 1)
        }

        func pageViewController(_ pager: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let page = pager.viewControllers?.first as? Page else { return }
            parent.state.current = page.id
            parent.state.isZoomed = false
        }

        /// Only straight down, and not while zoomed in: there a swipe moves the photo around.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pull = recognizer as? UIPanGestureRecognizer, !parent.state.isZoomed else { return false }
            let velocity = pull.velocity(in: nil)
            return velocity.y > abs(velocity.x)
        }

        @objc func pull(_ pull: UIPanGestureRecognizer) {
            let distance = max(0, pull.translation(in: nil).y)
            switch pull.state {
            case .changed:
                parent.state.drag = distance
            case .ended:
                let speed = pull.velocity(in: nil).y
                parent.drop(speed > 800 || (distance > 120 && speed > -100), pull.view?.bounds.height ?? 1000)
            case .cancelled, .failed:
                parent.drop(false, 0)
            default:
                break
            }
        }
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let isCurrent: Bool
    let tap: () -> Void
    let zoomed: (Bool) -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView() }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.tap = tap
        view.zoomed = zoomed
        view.image = image
        if !isCurrent && view.zoomScale != 1 { view.zoomScale = 1 }
    }
}

private final class ZoomView: UIScrollView, UIScrollViewDelegate {
    var tap: () -> Void = {}
    var zoomed: (Bool) -> Void = { _ in }
    /// The original replaces the smaller copy in place, even while zoomed in.
    var image: UIImage? {
        didSet {
            guard image !== oldValue else { return }
            picture.image = image
            setNeedsLayout()
        }
    }

    private let picture = UIImageView()
    private var fitted: (bounds: CGSize, ratio: CGFloat)?

    init() {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 5
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        addSubview(picture)

        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        single.require(toFail: double)
        addGestureRecognizer(double)
        addGestureRecognizer(single)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
        center()
    }

    /// In the middle for as long as it is smaller than the screen. With insets, because `zoom(to:)` misses its
    /// spot when the photo itself is moved.
    private func center() {
        let x = max(0, (bounds.width - contentSize.width) / 2), y = max(0, (bounds.height - contentSize.height) / 2)
        let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != inset { contentInset = inset }
    }

    /// Again only when the screen turns or folds, or for a photo of another shape: a copy's sides are rounded,
    /// so its shape differs a little from the original's.
    private func fit() {
        guard let size = image?.size, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let ratio = size.width / size.height
        if let fitted, fitted.bounds == bounds.size, abs(fitted.ratio / ratio - 1) < 0.01 { return }
        fitted = (bounds.size, ratio)
        zoomScale = 1
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        picture.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        contentSize = picture.frame.size
        center()
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { zoomed(scale > 1.01) }

    @objc private func tapped() { tap() }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > 1.01 { return setZoomScale(1, animated: true) }
        let point = recognizer.location(in: picture)
        let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
