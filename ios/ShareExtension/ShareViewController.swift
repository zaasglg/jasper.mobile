import UIKit
import UniformTypeIdentifiers
import Security
import ImageIO

private final class InboxSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class ShareViewController: UIViewController {
    private enum ImportError: Error { case invalidContent, signIn, workspace, rejected, uncertain }
    private let maxFileSize = 10 * 1024 * 1024
    private let nameField = UITextField()
    private let summary = UILabel()
    private let thumbnail = UIImageView()
    private let save = UIButton(type: .system)
    private let cancel = UIButton(type: .system)
    private var directory: URL?
    private var files: [[String: String]] = []
    private var sharedText = ""
    private let mode = UISegmentedControl(items: ["Новая задача", "Существующая"])
    private let search = UISearchTextField()
    private let picker = UIButton(type: .system)
    private var taskChoices: [(id: String, title: String)] = []
    private var selectedTask: String?
    private var taskScope: (token: String, workspace: String)?
    private var isLoadingTasks = false
    private var contentReady = false

    deinit {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        cancel.setImage(UIImage(systemName: "xmark"), for: .normal)
        cancel.accessibilityLabel = NSLocalizedString("Отмена", comment: "")
        cancel.tintColor = .secondaryLabel
        cancel.addTarget(self, action: #selector(cancelImport), for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [UIView(), cancel])
        cancel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        cancel.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let title = UILabel()
        title.text = NSLocalizedString("В Инбокс Jospar", comment: "")
        title.font = .preferredFont(forTextStyle: .title1)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits.insert(.header)
        summary.numberOfLines = 4
        summary.font = .preferredFont(forTextStyle: .subheadline)
        summary.adjustsFontForContentSizeCategory = true
        summary.textColor = .secondaryLabel
        summary.text = NSLocalizedString("Загрузка материалов…", comment: "")
        thumbnail.contentMode = .scaleAspectFill
        thumbnail.backgroundColor = .tertiarySystemFill
        thumbnail.tintColor = .secondaryLabel
        thumbnail.layer.cornerRadius = 10
        thumbnail.clipsToBounds = true
        thumbnail.isHidden = true
        thumbnail.widthAnchor.constraint(equalToConstant: 64).isActive = true
        thumbnail.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let preview = UIStackView(arrangedSubviews: [thumbnail, summary])
        preview.alignment = .center
        preview.spacing = 12
        preview.isLayoutMarginsRelativeArrangement = true
        preview.directionalLayoutMargins = .init(top: 12, leading: 12, bottom: 12, trailing: 12)
        preview.backgroundColor = .secondarySystemGroupedBackground
        preview.layer.cornerRadius = 16
        let nameLabel = UILabel()
        nameLabel.text = NSLocalizedString("Название задачи", comment: "")
        nameLabel.font = .preferredFont(forTextStyle: .subheadline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .secondaryLabel
        nameField.borderStyle = .roundedRect
        nameField.font = .preferredFont(forTextStyle: .body)
        nameField.adjustsFontForContentSizeCategory = true
        nameField.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        nameField.placeholder = NSLocalizedString("Название задачи", comment: "")
        nameField.accessibilityLabel = nameField.placeholder
        nameField.clearButtonMode = .whileEditing
        var action = UIButton.Configuration.filled()
        action.title = NSLocalizedString("Сохранить в Инбокс", comment: "")
        action.cornerStyle = .large
        action.contentInsets = .init(top: 14, leading: 16, bottom: 14, trailing: 16)
        save.configuration = action
        save.isEnabled = false
        save.addTarget(self, action: #selector(importItems), for: .touchUpInside)
        let field = UIStackView(arrangedSubviews: [nameLabel, nameField])
        field.axis = .vertical
        field.spacing = 8
        mode.selectedSegmentIndex = 0
        mode.addAction(UIAction { [weak self, weak field] _ in
            guard let self else { return }
            let existing = mode.selectedSegmentIndex == 1
            field?.isHidden = existing
            search.isHidden = !existing
            picker.isHidden = !existing
            save.configuration?.title = existing ? "Добавить к задаче" : "Сохранить в Инбокс"
            save.isEnabled = contentReady && (!existing || selectedTask != nil)
            if existing && taskScope == nil { loadTasks() }
        }, for: .valueChanged)
        search.placeholder = "Поиск по названию"
        search.isHidden = true
        search.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            selectedTask = nil
            save.isEnabled = false
            updateTaskMenu()
        }, for: .editingChanged)
        picker.isHidden = true
        picker.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        picker.setTitle("Выбрать задачу", for: .normal)
        picker.addAction(UIAction { [weak self] _ in self?.loadTasks() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [header, title, preview, mode, field, search, picker, save])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
        ])
        Task {
            do {
                try await stageItems()
                guard !Task.isCancelled else { return }
                let filename = files.first?["name"] ?? ""
                nameField.text = String((sharedText.split(separator: "\n").first.map(String.init)
                    ?? (filename as NSString).deletingPathExtension).prefix(500))
                showThumbnail()
                summary.text = ([sharedText] + files.compactMap { $0["name"] })
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                contentReady = true
                save.isEnabled = mode.selectedSegmentIndex == 0 || selectedTask != nil
            } catch {
                summary.text = NSLocalizedString("Выберите текст, ссылку, фото или PDF. Вложения — до 10 МБ суммарно.", comment: "")
            }
        }
    }

    private func loadTasks() {
        guard !isLoadingTasks, taskScope == nil else { return }
        isLoadingTasks = true
        picker.isEnabled = false
        picker.setTitle("Загрузка задач…", for: .normal)
        Task {
            defer { isLoadingTasks = false; picker.isEnabled = true }
            do {
                let scope = try currentScope()
                let url = URL(string: "https://josparbee.kz/api/inbox?archived=0&sort=1")!
                let data = try await requestInbox(url, scope: scope)
                let rows = inboxRows(try JSONSerialization.jsonObject(with: data))
                guard let rows else { throw ImportError.rejected }
                taskChoices = rows.compactMap { row in
                    let id = row["id"] as? String ?? (row["id"] as? NSNumber)?.stringValue
                    guard let id, !id.isEmpty, let title = row["title"] as? String, !title.isEmpty else { return nil }
                    return (id, title)
                }
                taskScope = scope
                updateTaskMenu()
            } catch {
                picker.setTitle("Не удалось загрузить задачи · Повторить", for: .normal)
            }
        }
    }

    private func inboxRows(_ value: Any) -> [[String: Any]]? {
        if let rows = value as? [[String: Any]] { return rows }
        guard let object = value as? [String: Any] else { return nil }
        for key in ["data", "inbox", "tasks", "items", "rows", "results"] {
            if let nested = object[key], let rows = inboxRows(nested) { return rows }
        }
        return nil
    }

    private func updateTaskMenu() {
        guard taskScope != nil else { return }
        let query = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = taskChoices.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        picker.menu = UIMenu(children: matches.prefix(30).map { task in
            UIAction(title: task.title, state: task.id == selectedTask ? .on : .off) { [weak self] _ in
                guard let self else { return }
                selectedTask = task.id
                search.resignFirstResponder()
                updateTaskMenu()
                save.isEnabled = contentReady && mode.selectedSegmentIndex == 1
            }
        })
        picker.showsMenuAsPrimaryAction = !matches.isEmpty
        let selectedTitle = taskChoices.first(where: { $0.id == selectedTask })?.title
        picker.setTitle(matches.isEmpty ? "Задачи не найдены" : (selectedTitle ?? "Выбрать задачу"), for: .normal)
    }

    private func showThumbnail() {
        guard let directory, let id = files.first?["file"] else { return }
        thumbnail.isHidden = false
        let url = directory.appendingPathComponent(id)
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: 216
           ] as CFDictionary) {
            thumbnail.image = UIImage(cgImage: image)
        } else {
            thumbnail.contentMode = .center
            thumbnail.image = UIImage(systemName: "doc")
        }
    }

    @objc private func cancelImport() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    @objc private func importItems(_ sender: UIButton) {
        let title = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = mode.selectedSegmentIndex == 1
        let task = existing ? selectedTask : nil
        guard existing ? task != nil : !title.isEmpty else {
            if !existing { nameField.becomeFirstResponder() }
            return
        }
        search.resignFirstResponder()
        mode.isEnabled = false
        search.isEnabled = false
        picker.isEnabled = false
        nameField.resignFirstResponder()
        nameField.isEnabled = false
        sender.isEnabled = false
        sender.configuration?.showsActivityIndicator = true
        cancel.isEnabled = false
        Task {
            do {
                try await sendToInbox(title: title, task: task)
                if let directory { try? FileManager.default.removeItem(at: directory) }
                extensionContext?.completeRequest(returningItems: nil)
            } catch {
                sender.configuration?.showsActivityIndicator = false
                let uncertain = (error as? ImportError) == .uncertain
                mode.isEnabled = !uncertain
                search.isEnabled = !uncertain
                picker.isEnabled = !uncertain
                sender.isEnabled = !uncertain
                nameField.isEnabled = !uncertain
                cancel.isEnabled = true
                let message: String
                switch error as? ImportError {
                case .invalidContent: message = "Название — до 500 символов, вложения — до 10 МБ суммарно."
                case .signIn: message = "Войдите в Jospar, чтобы отправлять в Инбокс."
                case .workspace: message = "Выберите рабочее пространство в Jospar."
                case .uncertain: message = "Сервер не подтвердил сохранение. Проверьте Инбокс перед повторной отправкой."
                default: message = "Проверьте материалы и подключение к интернету."
                }
                let alert = UIAlertController(
                    title: NSLocalizedString("Не удалось подтвердить сохранение", comment: ""),
                    message: NSLocalizedString(message, comment: ""),
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    private func stageItems() async throws {
        let inputs = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = inputs.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty, providers.count <= 3
        else { throw ImportError.invalidContent }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        directory = staging
        var text: [String] = []
        var files: [[String: String]] = []
        var totalBytes = 0
        for provider in providers {
            if let type = [UTType.image, .pdf].first(where: {
                provider.hasItemConformingToTypeIdentifier($0.identifier)
            }) {
                let filename = UUID().uuidString
                let destination = staging.appendingPathComponent(filename)
                let name = try await copyFile(provider, type: type, to: destination)
                totalBytes += try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard totalBytes <= maxFileSize else { throw ImportError.invalidContent }
                files.append(["file": filename, "name": name])
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                let url: NSURL = try await loadObject(provider, NSURL.self)
                guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
                      let value = url.absoluteString, value.utf8.count <= 65_536
                else { throw ImportError.invalidContent }
                text.append(value)
            } else {
                let value: NSString = try await loadObject(provider, NSString.self)
                let trimmed = (value as String).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.utf8.count <= 65_536 else { throw ImportError.invalidContent }
                text.append(trimmed)
            }
        }
        sharedText = text.joined(separator: "\n")
        self.files = files
    }

    private func keychainValue(_ account: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: account,
            kSecAttrService: "flutter_secure_storage_service",
            kSecAttrSynchronizable: false,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func currentScope() throws -> (token: String, workspace: String) {
        guard let token = keychainValue("access_token"), !token.isEmpty else { throw ImportError.signIn }
        guard let workspace = keychainValue("selected_workspace_id"), !workspace.isEmpty else { throw ImportError.workspace }
        return (token, workspace)
    }

    private func sendToInbox(title: String, task: String?) async throws {
        let scope = try currentScope()
        guard let directory, let endpoint = URL(string: "https://josparbee.kz/api/inbox"),
              task != nil || title.count <= 500 else { throw ImportError.invalidContent }
        var body: [String: Any] = ["title": title]
        var totalBytes = 0
        let attachments: [[String: Any]] = try files.map { file in
            guard let id = file["file"], let name = file["name"] else { throw ImportError.invalidContent }
            let data = try Data(contentsOf: directory.appendingPathComponent(id), options: .mappedIfSafe)
            totalBytes += data.count
            guard totalBytes <= maxFileSize else { throw ImportError.invalidContent }
            let mime = UTType(filenameExtension: (name as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            return ["id": id, "name": name, "size": data.count, "type": mime,
                    "dataUrl": "data:\(mime);base64,\(data.base64EncodedString())"]
        }
        var detail: [String: Any] = [:]
        if !attachments.isEmpty { detail["files"] = attachments }
        if !sharedText.isEmpty && sharedText != title { detail["description"] = sharedText }
        if let task {
            guard taskScope?.token == scope.token else { throw ImportError.signIn }
            guard taskScope?.workspace == scope.workspace else { throw ImportError.workspace }
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-_")
            guard let id = task.addingPercentEncoding(withAllowedCharacters: allowed),
                  let url = URL(string: "\(endpoint.absoluteString)/\(id)")
            else { throw ImportError.invalidContent }
            let data = try await requestInbox(url, scope: scope)
            guard let response = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { throw ImportError.rejected }
            let item = response["data"] as? [String: Any] ?? response
            let returnedID = item["id"] as? String ?? (item["id"] as? NSNumber)?.stringValue
            guard returnedID == task else { throw ImportError.rejected }
            let rawDetail = item["detail"]
            if let json = rawDetail as? String {
                guard let parsed = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
                else { throw ImportError.rejected }
                detail = parsed
            } else if let existing = rawDetail as? [String: Any] {
                detail = existing
            } else if rawDetail == nil || rawDetail is NSNull {
                detail = [:]
            } else {
                throw ImportError.rejected
            }
            if !attachments.isEmpty {
                guard detail["files"] == nil || detail["files"] is [Any] || detail["files"] is NSNull
                else { throw ImportError.rejected }
                let previous = detail["files"] as? [Any] ?? []
                let ids = Set(previous.compactMap { ($0 as? [String: Any])?["id"] as? String })
                detail["files"] = previous + attachments.filter { !ids.contains($0["id"] as? String ?? "") }
            }
            if !sharedText.isEmpty {
                let previous = detail["description"] as? String ?? item["description"] as? String ?? ""
                detail["description"] = [previous, sharedText].filter { !$0.isEmpty }.joined(separator: "\n\n")
            }
            _ = try await requestInbox(url, scope: scope, method: "PATCH", body: ["detail": detail])
            return
        }
        if !detail.isEmpty { body["detail"] = detail }
        _ = try await requestInbox(endpoint, scope: scope, method: "POST", body: body)
    }

    private func requestInbox(
        _ endpoint: URL, scope: (token: String, workspace: String),
        method: String = "GET", body: [String: Any]? = nil
    ) async throws -> Data {
        let (token, workspace) = scope
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0, options: [.withoutEscapingSlashes]) }
        guard (payload?.count ?? 0) <= 50 * 1024 * 1024 else { throw ImportError.invalidContent }
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(token.lowercased().hasPrefix("bearer ") ? token : "Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(workspace, forHTTPHeaderField: "X-Workspace-Id")
        guard keychainValue("access_token") == token else { throw ImportError.signIn }
        guard keychainValue("selected_workspace_id") == workspace else { throw ImportError.workspace }
        let session = URLSession(configuration: .ephemeral, delegate: InboxSessionDelegate(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let response: URLResponse
        let data: Data
        do {
            if let payload {
                (data, response) = try await session.upload(for: request, from: payload)
            } else {
                (data, response) = try await session.data(for: request)
            }
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw ImportError.rejected
        } catch {
            throw method == "GET" ? ImportError.rejected : ImportError.uncertain
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ImportError.uncertain }
        if status == 401 { throw ImportError.signIn }
        if status >= 500 && method != "GET" { throw ImportError.uncertain }
        guard (200..<300).contains(status) else { throw ImportError.rejected }
        return data
    }

    private func loadObject<T: NSItemProviderReading>(_ provider: NSItemProvider, _ type: T.Type) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadObject(ofClass: type) { value, error in
                if let value = value as? T {
                    continuation.resume(returning: value)
                } else {
                    continuation.resume(throwing: error ?? ImportError.invalidContent)
                }
            }
        }
    }

    private func copyFile(_ provider: NSItemProvider, type: UTType, to destination: URL) async throws -> String {
        let limit = maxFileSize
        let suggestedName = provider.suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                do {
                    guard let url else { throw error ?? ImportError.invalidContent }
                    let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                    guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= limit
                    else { throw ImportError.invalidContent }
                    try FileManager.default.copyItem(at: url, to: destination)
                    try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                          ofItemAtPath: destination.path)
                    let suggested = suggestedName ?? url.lastPathComponent
                    let name = (suggested as NSString).lastPathComponent
                    let ext = url.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "") : url.pathExtension
                    continuation.resume(returning: (name as NSString).pathExtension.isEmpty && !ext.isEmpty
                                        ? "\(name).\(ext)" : name)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
