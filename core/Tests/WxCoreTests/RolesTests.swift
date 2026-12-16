import Foundation
import Testing
@testable import WxCore

/// fixtures/roles.json: the same table the server's Wx.Permissions passes.
struct RolesFixture: Decodable {
    let roles: [String]
    let actions: [String]
    let capabilities: [String: [String]]
    let grants: [String: [String]]
    let manages: [String: [String]]
}

@Suite struct RolesTests {
    /// "editor+can_invite" is an editor whose can_invite is set.
    func member(_ key: String) -> (role: String, canInvite: Bool) {
        let parts = key.split(separator: "+").map(String.init)
        return (parts[0], parts.count > 1 && parts[1] == "can_invite")
    }

    @Test func theSharedFixtures() throws {
        let f = try Fixtures.load("roles.json", as: RolesFixture.self)
        #expect(f.roles == Roles.all)
        #expect(Roles.choosable == f.roles.filter { $0 != "owner" })

        for (key, actions) in f.capabilities {
            let m = member(key)
            for action in f.actions {
                #expect(Roles.can(m.role, canInvite: m.canInvite, action) == actions.contains(action), "\(key) \(action)")
                #expect(!Roles.can(m.role, canInvite: m.canInvite, accepted: false, action), "pending \(key) \(action)")
            }
        }
        for (key, granted) in f.grants {
            let m = member(key)
            for role in f.roles {
                #expect(Roles.canGrant(m.role, canInvite: m.canInvite, role) == granted.contains(role), "\(key) gives \(role)")
            }
            #expect(Roles.grantable(by: m.role, canInvite: m.canInvite) == Roles.choosable.filter(granted.contains), "\(key)")
        }
        for (key, managed) in f.manages {
            let m = member(key)
            for role in f.roles {
                #expect(Roles.canManage(m.role, target: role) == managed.contains(role), "\(key) on \(role)")
            }
        }
    }

    @Test func membershipsAnswerForThemselvesAndNeverManageThemselves() throws {
        func m(_ user: String, _ role: String, status: String = "accepted") -> MembershipRecord {
            MembershipRecord(id: user, revision: 1, userID: user, listID: "l", role: role, canInvite: false, status: status,
                             invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil)
        }
        let admin = m("ada", "admin"), owner = m("ann", "owner"), editor = m("ed", "editor")
        #expect(admin.mayInvite && admin.grantableRoles == ["admin", "editor", "commenter", "viewer"])
        #expect(admin.mayManage(editor) && !admin.mayManage(owner) && !admin.mayManage(admin))
        #expect(owner.mayManage(admin) && !editor.mayInvite && editor.grantableRoles.isEmpty)
        #expect(!m("pat", "admin", status: "pending").mayInvite)
        #expect(Roles.title("admin") == "Can edit and invite" && Roles.title("viewer") == "Can view")
    }
}
