//
//  MailSender.swift
//  Amys_FaceID
//
//  Sends a mail from the user's own mailbox to itself, straight to their mail provider. Uses the curl that comes with macOS.
//

import Foundation

nonisolated struct MailAccount: Codable, Equatable, Sendable {
    let address: String
    /// An app password: made for this app alone, and revocable without touching the real one.
    let password: String

    /// `nil` if `address` isn't one.
    init?(address: String, password: String) {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Google shows app passwords in groups of four; the spaces aren't part of them.
        let password = password.filter { !$0.isWhitespace && !$0.isNewline }
        guard address.range(of: #"\A[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]+\z"#, options: .regularExpression) != nil, !password.isEmpty else { return nil }
        self.address = address
        self.password = password
    }
}

nonisolated enum MailError: LocalizedError, Equatable {
    case unsupportedProvider
    case wrongPassword
    case unreachable
    case refused

    var errorDescription: String? {
        switch self {
        case .unsupportedProvider: return tr("Only Gmail, iCloud and Yahoo addresses work here.")
        case .wrongPassword: return tr("Sign-in failed. Check the address, and use an app password, not your usual one.")
        case .unreachable: return tr("Couldn't reach the mail server. Check your internet connection.")
        case .refused: return tr("The mail server didn't accept the message.")
        }
    }
}

nonisolated enum MailSender {
    static func server(for address: String) -> String? {
        switch address.split(separator: "@").last {
        case "gmail.com", "googlemail.com": return "smtps://smtp.gmail.com:465"
        case "icloud.com", "me.com", "mac.com": return "smtp://smtp.mail.me.com:587"
        case "yahoo.com", "yahoo.com.vn", "ymail.com": return "smtps://smtp.mail.yahoo.com:465"
        default: return nil
        }
    }

    /// Blocking; call from a background task.
    static func send(subject: String, body: String, photo: Data?, with account: MailAccount, server: String? = nil) throws {
        guard let server = server ?? Self.server(for: account.address) else { throw MailError.unsupportedProvider }
        // The password and the photo go through pipes: never on disk, nor in the process list.
        // The first line in is curl's sign-in setting, the rest is the message.
        let script = #"IFS= read -r login; exec /usr/bin/curl -q -sS --ssl-reqd --max-time 60 -K <(printf '%s\n' "$login") --url "$1" --mail-from "$2" --mail-rcpt "$2" -T -"#
        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = ["-c", script, "mail", server, account.address]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // Otherwise curl giving up halfway through would end this app too.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { throw MailError.refused }

        let login = "\(account.address):\(account.password)"
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var data = Data("user = \"\(login)\"\n".utf8)
        data.append(message(subject: subject, body: body, photo: photo, address: account.address))
        try? input.fileHandleForWriting.write(contentsOf: data)
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()

        switch process.terminationStatus {
        case 0: return
        case 67: throw MailError.wrongPassword
        case 5, 6, 7, 28, 35, 52, 55, 56: throw MailError.unreachable
        default: throw MailError.refused
        }
    }

    static func message(subject: String, body: String, photo: Data?, address: String, date: Date = Date()) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        let boundary = "amys-\(UUID().uuidString)"
        let wrapped: Data.Base64EncodingOptions = [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed]
        var lines = [
            "From: Amys_FaceID <\(address)>",
            "To: <\(address)>",
            "Subject: =?UTF-8?B?\(Data(subject.utf8).base64EncodedString())?=",
            "Date: \(formatter.string(from: date))",
            "Message-ID: <\(UUID().uuidString)@amys-faceid.local>",
            "MIME-Version: 1.0",
            "Content-Type: multipart/mixed; boundary=\"\(boundary)\"",
            "",
            "--\(boundary)",
            "Content-Type: text/plain; charset=utf-8",
            "Content-Transfer-Encoding: base64",
            "",
            Data(body.utf8).base64EncodedString(options: wrapped),
        ]
        if let photo {
            lines += [
                "--\(boundary)",
                "Content-Type: image/jpeg; name=\"face.jpg\"",
                "Content-Disposition: inline; filename=\"face.jpg\"",
                "Content-Transfer-Encoding: base64",
                "",
                photo.base64EncodedString(options: wrapped),
            ]
        }
        lines += ["--\(boundary)--", ""]
        return Data(lines.joined(separator: "\r\n").utf8)
    }
}
