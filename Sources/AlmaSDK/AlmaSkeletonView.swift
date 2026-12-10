#if canImport(UIKit)
import UIKit

/// Colours shared by the loading skeleton and the controller's background. Until the page
/// reports its real background these match the page's default light and dark surfaces.
enum AlmaPalette {
    static let pageBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 10 / 255, green: 10 / 255, blue: 10 / 255, alpha: 1) : .white
    }
    static let placeholder = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.10) : UIColor(white: 0, alpha: 0.06)
    }
}

/// Native stand-in for the chat page while it loads: the header (round avatar and two text
/// lines) at the top and the input pill at the bottom, softly pulsing. Respects Reduce Motion.
final class AlmaSkeletonView: UIView {
    private let pulsing = UIView()
    private static let pulseKey = "alma.pulse"
    private var isAnimating = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = AlmaPalette.pageBackground
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func block(height: CGFloat, width: CGFloat? = nil, radius: CGFloat? = nil) -> UIView {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = AlmaPalette.placeholder
        view.layer.cornerRadius = radius ?? height / 2
        view.layer.cornerCurve = .continuous
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        if let width { view.widthAnchor.constraint(equalToConstant: width).isActive = true }
        return view
    }

    private func build() {
        pulsing.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pulsing)
        let guide = safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            pulsing.topAnchor.constraint(equalTo: topAnchor),
            pulsing.bottomAnchor.constraint(equalTo: bottomAnchor),
            pulsing.leadingAnchor.constraint(equalTo: leadingAnchor),
            pulsing.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        let avatar = block(height: 40, width: 40)
        let title = block(height: 14, width: 140, radius: 7)
        let subtitle = block(height: 11, width: 90, radius: 5.5)
        let lines = UIStackView(arrangedSubviews: [title, subtitle])
        lines.translatesAutoresizingMaskIntoConstraints = false
        lines.axis = .vertical
        lines.alignment = .leading
        lines.spacing = 8
        let input = block(height: 48, radius: 24)

        [avatar, lines, input].forEach(pulsing.addSubview)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            avatar.topAnchor.constraint(equalTo: guide.topAnchor, constant: 14),
            lines.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            lines.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
            input.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            input.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            input.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12)
        ])
    }

    func startAnimating() {
        isAnimating = true
        applyAnimation()
    }

    func stopAnimating() {
        isAnimating = false
        pulsing.layer.removeAnimation(forKey: Self.pulseKey)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, isAnimating { applyAnimation() }
    }

    private func applyAnimation() {
        pulsing.layer.removeAnimation(forKey: Self.pulseKey)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.45
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulsing.layer.add(pulse, forKey: Self.pulseKey)
    }
}
#endif
