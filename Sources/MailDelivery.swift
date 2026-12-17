import Foundation

// Unique subject for each message handed to Mail.
struct MailTracking {
    let subject: String
    let recipient: String
    var messageID: String?

    init(recipient: String, subject: String = "Kindle · \(UUID().uuidString)", messageID: String? = nil) {
        self.subject = subject
        self.recipient = recipient
        self.messageID = messageID
    }

    var isValid: Bool {
        let prefix = "Kindle · "
        return subject.hasPrefix(prefix) && UUID(uuidString: String(subject.dropFirst(prefix.count))) != nil
            && KindleReader.accepts(recipient)
    }
}

enum MailDeliveryStatus: String, Codable {
    case notSent, unconfirmed, handedOff, outbox, sent

    var mailAdvice: String? {
        switch self {
        case .unconfirmed: SendNotice(.unknown).details
        case .outbox: localized("Письмо ждёт отправки. Проверь «Исходящие» в «Почте». Повторно отправлять книгу не нужно.",
                                "The email is queued. Check Outbox in Mail. No need to send the book again.")
        case .notSent: localized("Проверь адрес Kindle и уведомление об ошибке в «Почте».",
                                 "Check your Kindle address and the failure notice in Mail.")
        case .sent, .handedOff: nil
        }
    }

    var title: String {
        switch self {
        case .sent: localized("Отправлено", "Sent")
        case .notSent: localized("Ошибка отправки", "Sending failed")
        case .unconfirmed, .outbox, .handedOff: localized("Отправка", "Sending")
        }
    }
}

// Read only the machine-readable parts of an RFC 3464 report. Free text,
// localized subjects and the sender's display name cannot establish a failure.
