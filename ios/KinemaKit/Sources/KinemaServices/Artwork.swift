// Pictures by IMDb ID, from the host Cinemeta's own posters come from, so a card needs no extra lookup.
import KinemaCore

public enum Artwork {
    static func url(_ kind: String, _ size: String, _ id: String) -> String { "https://images.metahub.space/\(kind)/\(size)/\(id)/img" }

    static func poster(_ id: String) -> String { url("poster", "small", id) }

    /** A wide picture of the title; nil without an IMDb ID. */
    public static func backdrop(_ ref: TitleRef) -> String? { ref.imdbId.map { url("background", "medium", $0) } }

    /** The title's name as drawn on its poster, on a clear background. Not every title has one. */
    public static func logo(_ ref: TitleRef) -> String? { ref.imdbId.map { url("logo", "medium", $0) } }
}
