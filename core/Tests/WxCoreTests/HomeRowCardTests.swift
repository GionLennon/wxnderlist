import Foundation
import Testing
@testable import WxCore

/// A lifted Home screen row is exactly its cell, rounded where its group is. The numbers are
/// the simulator's (iPhone, iOS 26): a list's content 330 × 14 at (36, y) in a cell 370 wide at
/// x 16, 44 tall in the middle of a group and 6 taller at a group's top or bottom edge.
struct HomeRowCardTests {
    @Test func aRowAloneInItsGroupIsTheWholeCellRoundedAllRound() {
        let card = HomeRowCard.card(cell: .init(x: 16, y: 332.5, width: 370, height: 56),
                                    content: .init(x: 36, y: 353.5, width: 330, height: 14), first: true, last: true)
        #expect(card.frame == .init(x: -20, y: -21, width: 370, height: 56))
        #expect(card.topRadius == 26 && card.bottomRadius == 26)
    }

    @Test func aGroupsFirstRowIsRoundedAtTheTopAndLastAtTheBottom() {
        let first = HomeRowCard.card(cell: .init(x: 16, y: 332.5, width: 370, height: 50),
                                     content: .init(x: 36, y: 353.5, width: 330, height: 14), first: true, last: false)
        #expect(first.frame == .init(x: -20, y: -21, width: 370, height: 50))
        #expect(first.topRadius == HomeRowCard.groupRadius && first.bottomRadius == HomeRowCard.innerRadius)
        let last = HomeRowCard.card(cell: .init(x: 16, y: 426.5, width: 370, height: 50),
                                    content: .init(x: 36, y: 441.5, width: 330, height: 14), first: false, last: true)
        #expect(last.frame == .init(x: -20, y: -15, width: 370, height: 50))
        #expect(last.topRadius == HomeRowCard.innerRadius && last.bottomRadius == HomeRowCard.groupRadius)
    }

    @Test func aMiddleRowIsItsCellWithSmallCorners() {
        // A folder's list is indented: its content starts further in, the cell doesn't.
        let card = HomeRowCard.card(cell: .init(x: 16, y: 382.5, width: 370, height: 44),
                                    content: .init(x: 48, y: 397.5, width: 318, height: 14), first: false, last: false)
        #expect(card.frame == .init(x: -32, y: -15, width: 370, height: 44))
        #expect(card.topRadius == 10 && card.bottomRadius == 10)
    }
}
