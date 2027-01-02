import XCTest
@testable import BlankTabView

final class MusicTests: XCTestCase {
    func testLRCMultipleTimestampsAndSorting() {
        let parsed = MusicLyricsParser.parse(
            original: "[00:01.00][00:03.50]副歌\n[00:02.20]第二句"
        )
        XCTAssertTrue(parsed.isTimed)
        XCTAssertEqual(parsed.lines.map(\.text), ["副歌", "第二句", "副歌"])
        XCTAssertEqual(parsed.lines[0].time, 1.0, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[1].time, 2.2, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[2].time, 3.5, accuracy: 0.001)
    }

    func testLRCOffsetAndTranslationMerge() {
        let parsed = MusicLyricsParser.parse(
            original: "[offset:500]\n[00:10.00]第一句\n[00:20.00]第二句",
            translation: "[00:10.50]First line\n[00:20.50]Second line",
            source: "测试"
        )
        XCTAssertEqual(parsed.lines[0].time, 10.5, accuracy: 0.001)
        XCTAssertEqual(parsed.lines[0].translation, "First line")
        XCTAssertEqual(parsed.lines[1].translation, "Second line")
        XCTAssertEqual(parsed.source, "测试")
    }

    func testLyricsUntimedFallbackAndCurrentLine() {
        let plain = MusicLyricsParser.parse(original: "第一行\n第二行")
        XCTAssertFalse(plain.isTimed)
        XCTAssertEqual(plain.lines.map(\.text), ["第一行", "第二行"])
        XCTAssertNil(plain.lineIndex(at: 3))

        let timed = MusicLyricsParser.parse(
            original: "[00:01.00]一\n[00:03.00]二\n[00:05.00]三"
        )
        XCTAssertEqual(timed.lineIndex(at: 0), 0)
        XCTAssertEqual(timed.lineIndex(at: 2), 0)
        XCTAssertEqual(timed.lineIndex(at: 3.05), 1)
        XCTAssertEqual(timed.lineIndex(at: 20), 2)
    }

    func testEmptyLyrics() {
        XCTAssertTrue(MusicLyricsParser.parse(original: "  \n ").isEmpty)
        XCTAssertTrue(MusicLyrics.empty.isEmpty)
        XCTAssertNil(MusicLyrics.empty.lineIndex(at: 0))
    }

    func testDecodeRecommendedPlaylists() throws {
        let json = """
        {"result":[
          {"id":1,"name":"每日推荐","picUrl":"http://p1.music.126.net/cover.jpg","trackCount":3,"creator":{"nickname":"编辑"}},
          {"id":2,"name":"没有封面","trackCount":0}
        ]}
        """
        let playlists = try NeteaseMusicAPI.decodeRecommendedPlaylists(Data(json.utf8))
        XCTAssertEqual(playlists.count, 2)
        XCTAssertEqual(playlists[0].title, "每日推荐")
        XCTAssertEqual(playlists[0].creator, "编辑")
        XCTAssertEqual(playlists[0].artworkURL, "https://p1.music.126.net/cover.jpg")
        XCTAssertEqual(playlists[0].trackCount, 3)
        XCTAssertEqual(playlists[1].creator, "网易云音乐")
        XCTAssertNil(playlists[1].artworkURL)
    }

    func testDecodePlaylistDetailAndTracks() throws {
        let json = """
        {"playlist":{
          "id":123,"name":"夜航歌单","coverImgUrl":"http://p1.music.126.net/pl.jpg",
          "trackCount":2,"description":"一段描述","creator":{"nickname":"网易云音乐"},
          "tracks":[
            {"id":111,"name":"夜航","ar":[{"name":"林间电台"},{"name":"Luna"}],"al":{"name":"NIGHT FLIGHT","picUrl":"http://p1.music.126.net/a.jpg"},"dt":248000,"fee":0},
            {"id":222,"name":"星河漫游","ar":[{"name":"林间电台"}],"al":{"name":"NIGHT FLIGHT"},"dt":272000,"fee":1}
          ]
        }}
        """
        let playlist = try NeteaseMusicAPI.decodePlaylistDetail(Data(json.utf8))
        XCTAssertEqual(playlist.title, "夜航歌单")
        XCTAssertEqual(playlist.trackCount, 2)
        XCTAssertEqual(playlist.tracks.count, 2)
        XCTAssertEqual(playlist.tracks[0].artist, "林间电台 / Luna")
        XCTAssertEqual(playlist.tracks[0].album, "NIGHT FLIGHT")
        XCTAssertEqual(playlist.tracks[0].duration, 248, accuracy: 0.001)
        XCTAssertEqual(playlist.tracks[0].artworkURL, "https://p1.music.126.net/a.jpg")
        XCTAssertTrue(playlist.tracks[1].artworkURL == nil)
    }

    func testDecodeSearchSongsAndNewSongs() throws {
        let songJSON = """
        {"result":{"songs":[
          {"id":66842,"name":"十年","artists":[{"name":"陈奕迅"}],"album":{"name":"黑白灰"},"duration":205423,"fee":1}
        ]}}
        """
        let songs = try NeteaseMusicAPI.decodeSearchSongs(Data(songJSON.utf8))
        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs[0].id, "online:66842")
        XCTAssertEqual(songs[0].title, "十年")
        XCTAssertEqual(songs[0].artist, "陈奕迅")
        XCTAssertEqual(songs[0].duration, 205.423, accuracy: 0.001)
        XCTAssertEqual(songs[0].accessLabel, "VIP")

        let newJSON = """
        {"result":[{"song":{
          "id":333,"name":"年上男","artists":[{"name":"迪诺哥"}],
          "album":{"name":"单曲","picUrl":"http://p1.music.126.net/new.jpg"},
          "duration":200000,"fee":8
        }}]}
        """
        let newSongs = try NeteaseMusicAPI.decodeNewSongs(Data(newJSON.utf8))
        XCTAssertEqual(newSongs.count, 1)
        XCTAssertEqual(newSongs[0].artworkURL, "https://p1.music.126.net/new.jpg")
        XCTAssertEqual(newSongs[0].accessLabel, "在线")
    }

    func testDecodeLyricsAndStreamURL() throws {
        let lyricJSON = """
        {"lrc":{"lyric":"[00:01.00]第一句\\n[00:03.00]第二句"},"tlyric":{"lyric":"[00:01.00]First line\\n[00:03.00]Second line"}}
        """
        let lyrics = try NeteaseMusicAPI.decodeLyrics(Data(lyricJSON.utf8))
        XCTAssertEqual(lyrics.lines.count, 2)
        XCTAssertEqual(lyrics.lines[0].translation, "First line")
        XCTAssertEqual(lyrics.source, "网易云音乐")

        let empty = try NeteaseMusicAPI.decodeLyrics(Data("{}".utf8))
        XCTAssertTrue(empty.isEmpty)

        let streamJSON = #"{"data":[{"url":"http://m10.music.126.net/sample.mp3","br":320000}]}"#
        let url = try NeteaseMusicAPI.decodeStreamURL(Data(streamJSON.utf8))
        XCTAssertEqual(url?.absoluteString, "https://m10.music.126.net/sample.mp3")
        let noURL = try NeteaseMusicAPI.decodeStreamURL(Data(#"{"data":[{"url":null}]}"#.utf8))
        XCTAssertNil(noURL)
    }
}

@MainActor
final class MusicLibraryStoreTests: XCTestCase {
    private func makeTrack() -> MusicTrack {
        MusicTrack.online(
            id: 1,
            title: "测试歌曲",
            artist: "测试艺人",
            album: "测试专辑",
            duration: 180,
            artworkURL: nil,
            fee: 0
        )
    }

    func testLibraryCreatesAndFillsPlaylist() {
        let store = MusicLibraryStore(persistenceEnabled: false)
        let track = makeTrack()
        XCTAssertFalse(store.isFavorite(track))
        store.toggleFavorite(track)
        XCTAssertTrue(store.isFavorite(track))

        let created = store.createPlaylist(named: "测试歌单")
        XCTAssertNotNil(created)
        guard let created else { return }
        XCTAssertTrue(store.add(track, toPlaylist: created.id))
        XCTAssertFalse(store.add(track, toPlaylist: created.id))
        XCTAssertEqual(store.playlist(withID: created.id)?.tracks.count, 1)

        store.remove(track, fromPlaylist: created.id)
        XCTAssertEqual(store.playlist(withID: created.id)?.tracks.count, 0)

        store.deletePlaylist(id: created.id)
        XCTAssertNil(store.playlist(withID: created.id))
    }

    func testFavoriteToggle() {
        let store = MusicLibraryStore(persistenceEnabled: false)
        let track = makeTrack()
        let wasFavorite = store.isFavorite(track)
        store.toggleFavorite(track)
        XCTAssertEqual(store.isFavorite(track), !wasFavorite)
        XCTAssertEqual(store.favoritePlaylist.tracks.contains { $0.id == track.id }, !wasFavorite)
    }
}
