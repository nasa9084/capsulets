import UIKit

/// The share extension: saves the shared text or URL to the clip notebook without any compose screen,
/// shows a short confirmation and closes. Data goes to the App Group shared with Capsulets (ClipsStore)
final class ShareViewController: UIViewController {
    private let messageLabel = UILabel()
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let panel = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        panel.layer.cornerRadius = 16
        panel.clipsToBounds = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        messageLabel.text = "保存しています…"
        messageLabel.font = .preferredFont(forTextStyle: .headline)
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView.addSubview(messageLabel)

        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            panel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -64),
            messageLabel.topAnchor.constraint(equalTo: panel.contentView.topAnchor, constant: 20),
            messageLabel.bottomAnchor.constraint(equalTo: panel.contentView.bottomAnchor, constant: -20),
            messageLabel.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor, constant: 28),
            messageLabel.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor, constant: -28),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task { await save() }
    }

    private func save() async {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        // Some apps hand over the selected text only as the item's text, not as an attachment
        let fallback = items.lazy.compactMap { $0.attributedContentText?.string }.first
        var text = await ClipsItemProviders.text(from: providers)
        if text.flatMap(ClipLogic.normalized) == nil {
            text = fallback
        }

        if let text, ClipLogic.normalized(text) != nil {
            ClipsStore.add(text)
            finish(message: "クリップ帳に保存しました")
        } else {
            finish(message: "保存できるテキストがありません")
        }
    }

    private func finish(message: String) {
        messageLabel.text = message
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            extensionContext?.completeRequest(returningItems: nil)
        }
    }
}
