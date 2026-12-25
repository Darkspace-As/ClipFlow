import Foundation
import XCTest
@testable import ClipCore

final class ProviderTests: XCTestCase {
    private let testID = String(repeating:"a",count:64)

    func testOnlyExplicitTraktDetailsCanFormARequest() throws {
        let source = try XCTUnwrap(URL(string:"https://trakt.tv/movies/a-film-2021"))
        let lookup = try XCTUnwrap(TraktLookup(source:source,clientID:testID))
        let request = lookup.request
        XCTAssertEqual(request.url?.absoluteString,"https://api.trakt.tv/movies/a-film-2021?extended=full")
        XCTAssertEqual(request.httpMethod,"GET")
        XCTAssertEqual(request.value(forHTTPHeaderField:"trakt-api-key"),testID)
        XCTAssertEqual(request.value(forHTTPHeaderField:"trakt-api-version"),"2")
        XCTAssertNil(request.value(forHTTPHeaderField:"Authorization"))
        XCTAssertNil(TraktLookup(source:source,clientID:"$(CLIPFLOW_TRAKT_CLIENT_ID)"))
        XCTAssertNil(TraktLookup(source:source,clientID:testID + "\r\n"))
        for hostPath in ["trakt.tv.evil.test/movies/a","forums.trakt.tv/movies/a",
                         "user@trakt.tv/movies/a","trakt.tv/movies/a?private=1","trakt.tv/movies/a#info",
                         "trakt.tv/movies/a%2Fb","trakt.tv/shows/a/seasons/1","trakt.tv/users/me",
                         "trakt.tv:443/movies/a","trakt.tv/movies/..","trakt.tv/movies/a/comments"] {
            let url = try XCTUnwrap(URL(string:"https://" + hostPath))
            XCTAssertNil(TraktLookup(source:url,clientID:testID),hostPath)
        }
    }

    func testTraktOverviewMustBelongToSelectedWork() throws {
        func query(_ work:String) throws -> TraktLookup {
            let source = try XCTUnwrap(URL(string:"https://app.trakt.tv/shows/" + work + "/"))
            return try XCTUnwrap(TraktLookup(source:source,clientID:testID))
        }
        let data = Data(#"{"title":"Series","year":2021,"overview":"A brief summary.","ids":{"trakt":24,"slug":"series-2021"}}"#.utf8)
        let lookup = try query("series-2021")
        XCTAssertEqual(try lookup.summary(data).overview,"A brief summary.")
        XCTAssertEqual(try query("24").summary(data).year,2021)
        XCTAssertThrowsError(try query("25").summary(data))
        XCTAssertThrowsError(try query("different").summary(data))
        XCTAssertThrowsError(try lookup.summary(Data(#"{"title":"No text","overview":"  ","ids":{"trakt":24,"slug":"series-2021"}}"#.utf8)))
        XCTAssertThrowsError(try lookup.summary(Data(#"{"error":"unauthorized"}"#.utf8)))
    }
}
