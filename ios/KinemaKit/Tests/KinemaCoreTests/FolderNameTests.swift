import KinemaCore
import Testing

@Suite struct FolderNameTests {
    @Test(arguments: [
        ("Tears of Steel (2012).mov", "Tears of Steel", 2012),
        ("Blade.Runner.2049.2017.1080p.BluRay.x264.mkv", "Blade Runner 2049", 2017),
        ("2012 (2009).mkv", "2012", 2009),
        ("1917.2019.2160p.mkv", "1917", 2019),
        ("Heat (1995)/heat-disc1.mkv", "Heat", 1995),
        ("Mr. Nobody (2009).mkv", "Mr. Nobody", 2009),
        ("Some.Film.1080p.WEB-DL.mkv", "Some Film", nil),
        ("Holiday video.mp4", "Holiday video", nil),
        ("1984.mkv", "1984", nil),
    ] as [(String, String, Int?)])
    func movies(path: String, title: String, year: Int?) {
        #expect(FolderName.parse(path) == FolderName(title: title, year: year))
    }

    @Test(arguments: [
        ("The.Wire.S01E02.720p.mkv", "The Wire", nil, 1, 2),
        ("The Wire/Season 1/S01E02 - The Detail.mkv", "The Wire", nil, 1, 2),
        ("Fargo (2014)/Season 02/02 - Before the Law.mkv", "Fargo", 2014, 2, 2),
        ("Show/Specials/Episode 3.mkv", "Show", nil, 0, 3),
        ("Show 3x04.avi", "Show", nil, 3, 4),
        ("Doctor Who (2005) - s10e12.mkv", "Doctor Who", 2005, 10, 12),
    ] as [(String, String, Int?, Int, Int)])
    func episodes(path: String, title: String, year: Int?, season: Int, episode: Int) {
        #expect(FolderName.parse(path) == FolderName(title: title, year: year, season: season, episode: episode))
    }

    @Test func anImdbIdInTheNameIsKept() {
        let n = FolderName.parse("Dune {imdb-tt1160419}/Dune.mkv")
        #expect(n.imdbId == "tt1160419")
        #expect(FolderName.parse("Dune (2021) [tt1160419].mkv") == FolderName(title: "Dune", year: 2021, imdbId: "tt1160419"))
    }

    private let dunes = [
        TitleRef(id: "tt1", kind: .movie, name: "Dune", year: "1984"),
        TitleRef(id: "tt2", kind: .movie, name: "Dune", year: "2021"),
        TitleRef(id: "tt3", kind: .movie, name: "Dune: Part Two", year: "2024"),
    ]

    @Test func picksOnlyWhatIsCertain() {
        #expect(FolderName.pick(FolderName(title: "Dune", year: 2021), from: dunes)?.id == "tt2")
        #expect(FolderName.pick(FolderName(title: "Dune", year: 2020), from: dunes)?.id == "tt2")
        #expect(FolderName.pick(FolderName(title: "dune - part two"), from: dunes)?.id == "tt3")
        // Two films share the name, or none has that year: no guess.
        #expect(FolderName.pick(FolderName(title: "Dune"), from: dunes) == nil)
        #expect(FolderName.pick(FolderName(title: "Dune", year: 2000), from: dunes) == nil)
        #expect(FolderName.pick(FolderName(title: "Dune", season: 1, episode: 1), from: dunes) == nil)
    }
}
