// FSIProgressView.swift
// The "Preparing…" overlay the Share Extension shows while it copies large files
// (a long video can take several seconds). Purely visual: it never touches the data.

import UIKit

final class FSIProgressView: UIView {
    private let spinner = UIActivityIndicatorView(style: .large)
    private let label = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.systemBackground.withAlphaComponent(0.94)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]

        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true

        spinner.startAnimating()

        let stack = UIStackView(arrangedSubviews: [spinner, label, bar])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32),
            stack.widthAnchor.constraint(equalToConstant: 240),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// `fraction` is 0...1. Pass nil to show only the spinner (progress unknown).
    func update(text: String, fraction: Float?) {
        label.text = text
        bar.isHidden = fraction == nil
        if let fraction = fraction {
            bar.setProgress(min(max(fraction, 0), 1), animated: true)
        }
    }
}
