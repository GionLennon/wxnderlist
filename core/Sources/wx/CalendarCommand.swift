import ArgumentParser
import Foundation
import WxCore

/// Mail to Wxnderlist: a secret URL that turns emails into to-dos.
struct MailURLCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "mail-url", abstract: "A URL that turns emails into to-dos in your Inbox (replaces the old one).")
    @OptionGroup var common: Common

    func run() async throws {
        try await withSession(common) { s in
            let url = try await s.engine.mailInURL()
            print(url.absoluteString)
            print("Send it a raw email (curl --data-binary @message.eml -H 'content-type: message/rfc822' URL) or point an inbound-mail webhook at it. Subject → title, text → note.")
        }
    }
}

/// A calendar feed of your to-dos with due dates, to subscribe to in any
/// calendar app. Each call makes a new URL (the old one stops working).
struct CalendarCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "calendar-url", abstract: "A calendar feed URL of your to-dos with due dates (replaces the old one).")
    @OptionGroup var common: Common
    @Flag(help: "Turn the feed off.") var off = false

    func run() async throws {
        try await withSession(common) { s in
            if off {
                try await s.engine.turnOffCalendarFeed()
                print("The calendar feed is off.")
            } else {
                let url = try await s.engine.calendarFeedURL()
                print(url.absoluteString)
                print("Subscribe in your calendar app (webcal://\(url.host ?? "")\(url.port.map { ":\($0)" } ?? "")\(url.path)). Anyone with the URL can see these to-dos.")
            }
        }
    }
}
