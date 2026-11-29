import Foundation
import Testing
@testable import PalDebugKit

@Test func bodiesWithinTheBudgetAreKeptWhole() async throws {
    let store = NetworkLogStore()
    let body = Data(repeating: 1, count: 100_000)
    await store.record(logEntry("/a", request: keptBody(body), response: keptBody(body)))
    let entry = try #require(await store.all.first)
    #expect(entry.requestBody?.data == body)
    #expect(entry.responseBody?.data == body)
    #expect(entry.responseBody?.isCut == false)
}

@Test func pastTheBudgetTheOldestCallsLoseTheirBodiesAndKeepTheirRows() async {
    let store = NetworkLogStore(bodyBudget: 100)
    for path in ["/1", "/2", "/3"] {
        await store.record(logEntry(path, response: keptBody(bytes: 40)))
    }
    let all = await store.all
    #expect(all.map(\.url) == ["/1", "/2", "/3"])
    #expect(all[0].responseBody?.content == .dropped)
    #expect(all[0].responseBody?.size == 40)
    #expect(all[0].droppedBodyCount == 1)
    #expect(all[1].responseBody?.data?.count == 40)
    #expect(all[2].responseBody?.data?.count == 40)
}

@Test func aCallLosesBothItsBodiesAtOnce() async {
    let store = NetworkLogStore(bodyBudget: 100)
    await store.record(logEntry("/old", request: keptBody(bytes: 30), response: keptBody(bytes: 30)))
    await store.record(logEntry("/new", response: keptBody(bytes: 60)))
    let all = await store.all
    #expect(all[0].droppedBodyCount == 2)
    #expect(all[1].droppedBodyCount == 0)
    #expect(all[1].responseBody?.data?.count == 60)
}

@Test func aBodyBiggerThanTheBudgetIsCutToIt() async throws {
    let store = NetworkLogStore(bodyBudget: 100)
    await store.record(logEntry("/old", response: keptBody(bytes: 10)))
    let big = Data((0..<150).map { UInt8($0) })
    await store.record(logEntry("/big", response: keptBody(big)))
    let all = await store.all
    let cut = try #require(all[1].responseBody)
    #expect(cut.data == big.prefix(100))
    #expect(cut.size == 150)
    #expect(cut.isCut)
    #expect(all[0].responseBody?.content == .dropped)
}

@Test func aCutCopiesTheBytesItKeeps() async throws {
    let store = NetworkLogStore(bodyBudget: 100)
    let big = Data(repeating: 7, count: 1_000)
    await store.record(logEntry("/big", response: keptBody(big)))
    let kept = try #require(await store.all.first?.responseBody?.data)
    let original = big.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) }
    let copy = kept.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) }
    #expect(original != copy)
}

@Test func aCallKeepsItsResponseFirstAndItsRequestGetsWhatIsLeft() async throws {
    let store = NetworkLogStore(bodyBudget: 100)
    await store.record(logEntry("/upload", request: keptBody(bytes: 80), response: keptBody(bytes: 60)))
    let entry = try #require(await store.all.first)
    #expect(entry.responseBody?.data?.count == 60)
    #expect(entry.requestBody?.data?.count == 40)
    #expect(entry.requestBody?.size == 80)
}

@Test func aResponseAsBigAsTheBudgetLeavesItsRequestNoRoom() async throws {
    let store = NetworkLogStore(bodyBudget: 100)
    await store.record(logEntry("/upload", request: keptBody(bytes: 50), response: keptBody(bytes: 100)))
    let entry = try #require(await store.all.first)
    #expect(entry.responseBody?.data?.count == 100)
    #expect(entry.requestBody?.content == .dropped)
    #expect(entry.droppedBodyCount == 1)
}

@Test func rowsLeavingTheBufferFreeTheirBodies() async {
    let store = NetworkLogStore(cap: 2, bodyBudget: 100)
    for path in ["/1", "/2", "/3"] {
        await store.record(logEntry(path, response: keptBody(bytes: 40)))
    }
    let all = await store.all
    #expect(all.map(\.url) == ["/2", "/3"])
    #expect(all.allSatisfy { $0.droppedBodyCount == 0 })
}

@Test func clearingTheLogEmptiesItsBudget() async {
    let store = NetworkLogStore(bodyBudget: 100)
    await store.record(logEntry("/before", response: keptBody(bytes: 90)))
    await store.clear()
    await store.record(logEntry("/1", response: keptBody(bytes: 60)))
    await store.record(logEntry("/2", response: keptBody(bytes: 30)))
    #expect(await store.all.allSatisfy { $0.droppedBodyCount == 0 })
}
