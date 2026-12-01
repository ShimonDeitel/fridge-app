import XCTest
@testable import Fridge

final class FridgeTests: XCTestCase {
    func testInviteLinkRoundTripsThroughTheWebPage() throws {
        let url = InviteLink.make(userID: "_abc123", name: "Dana Lee")
        XCTAssertTrue(url.absoluteString.hasPrefix("https://shimondeitel.github.io/fridge-app/add/#"))
        let parsed = try XCTUnwrap(InviteLink.parse(url))
        XCTAssertEqual(parsed.userID, "_abc123")
        XCTAssertEqual(parsed.name, "Dana Lee")
    }

    func testInviteLinkReadsTheAppSchemeForm() throws {
        let url = try XCTUnwrap(URL(string: "fridgeapp://add?u=_xyz&n=Sam%20%26%20Co"))
        let parsed = try XCTUnwrap(InviteLink.parse(url))
        XCTAssertEqual(parsed.userID, "_xyz")
        XCTAssertEqual(parsed.name, "Sam & Co")
    }

    func testInviteLinkIgnoresOtherLinks() {
        XCTAssertNil(InviteLink.parse(URL(string: "https://example.com/add/#u=1")!))
        XCTAssertNil(InviteLink.parse(URL(string: "fridgeapp://open")!))
    }

    func testUpsertKeepsLovesAndVisibleHidesBlockedAndHidden() {
        var state = AppState()
        state.meID = "me"
        let a = PostItem(recordName: "a", ownerID: "f1", ownerName: "F1", date: Date(timeIntervalSince1970: 100), imageFile: "a.jpg", lovedBy: ["me"], isMine: false)
        let b = PostItem(recordName: "b", ownerID: "f2", ownerName: "F2", date: Date(timeIntervalSince1970: 200), imageFile: "b.jpg", isMine: false)
        let c = PostItem(recordName: "c", ownerID: "f1", ownerName: "F1", date: Date(timeIntervalSince1970: 300), imageFile: "c.jpg", isMine: false)
        state.upsert(a)
        state.upsert(b)
        state.upsert(c)
        var again = a
        again.lovedBy = ["f2"]
        state.upsert(again)
        XCTAssertEqual(state.posts.first { $0.key == a.key }?.lovedBy, ["f2", "me"])
        XCTAssertEqual(state.visiblePosts.map(\.recordName), ["c", "b", "a"])
        state.hidden = [c.key]
        state.blocked = ["f2"]
        XCTAssertEqual(state.visiblePosts.map(\.recordName), ["a"])
    }

    func testTrimDropsOldestAndRemoveFriendDropsTheirPosts() {
        var state = AppState()
        for index in 0..<5 {
            state.upsert(PostItem(recordName: "p\(index)", ownerID: index.isMultiple(of: 2) ? "f1" : "f2", ownerName: "",
                                  date: Date(timeIntervalSince1970: Double(index)), imageFile: "p\(index).jpg", isMine: false))
        }
        XCTAssertEqual(Set(state.trim(keep: 3)), ["p0.jpg", "p1.jpg"])
        XCTAssertEqual(state.posts.count, 3)
        state.friends = [Person(id: "f1", name: "One"), Person(id: "f2", name: "Two")]
        let files = state.removeFriend("f1")
        XCTAssertEqual(Set(files), ["p2.jpg", "p4.jpg"])
        XCTAssertEqual(state.friends.map(\.id), ["f2"])
        XCTAssertTrue(state.posts.allSatisfy { $0.ownerID == "f2" })
    }

    func testAddFriendKeepsARealNameAndClearsOutgoing() {
        var state = AppState()
        state.outgoing = [Person(id: "f1", name: "Dana")]
        state.addFriend(Person(id: "f1", name: "Dana"))
        state.addFriend(Person(id: "f1", name: "A friend"))
        XCTAssertEqual(state.friends, [Person(id: "f1", name: "Dana")])
        XCTAssertTrue(state.outgoing.isEmpty)
    }

    func testCardHasTheRightShape() {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
        }
        let card = ImageKit.card(photo: photo, drawing: nil)
        XCTAssertEqual(card.size.width, ImageKit.cardWidth)
        XCTAssertEqual(card.size.height, ImageKit.cardHeight)
        XCTAssertNotNil(ImageKit.jpeg(card))
    }

    func testStoreUpdatesPersist() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = LocalStore(directory: folder)
        store.update { $0.meName = "Dana" }
        XCTAssertEqual(LocalStore(directory: folder).load().meName, "Dana")
    }

    func testShortAgo() {
        XCTAssertEqual(Date().shortAgo, "now")
        XCTAssertEqual(Date().addingTimeInterval(-300).shortAgo, "5m")
        XCTAssertEqual(Date().addingTimeInterval(-7200).shortAgo, "2h")
    }
}
