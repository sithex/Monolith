pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

Column {
    id: root

    property string value: "blob"
    property bool disabled: false

    signal pickCharacter(string id)

    spacing: 10
    Layout.fillWidth: true

    property string query: ""
    property string filterGroup: "All"

    readonly property var groupNames: ["Originals", "Games", "Warhammer 40K", "Fantasy"]

    readonly property var characters: [
        {
            id: "blob", name: "Blob", group: "Originals", source: "", viewBox: 16,
            layers: []
        },
        {
            id: "drizzle", name: "Drizzle", group: "Originals", source: "", viewBox: 26,
            layers: [
                ["#1d1a33", "M9 1h7v1h-7zM8 2h1v1h-1zM16 2h1v1h-1zM7 3h1v1h-1zM17 3h1v1h-1zM6 4h1v1h-1zM18 4h1v1h-1zM6 5h1v1h-1zM18 5h4v1h-4zM4 6h2v1h-2zM22 6h1v1h-1zM3 7h1v1h-1zM23 7h1v1h-1zM2 8h1v1h-1zM24 8h1v1h-1zM1 9h1v1h-1zM24 9h1v1h-1zM1 10h1v1h-1zM25 10h1v1h-1zM1 11h1v1h-1zM25 11h1v1h-1zM1 12h1v1h-1zM25 12h1v1h-1zM1 13h1v1h-1zM24 13h1v1h-1zM1 14h1v1h-1zM24 14h1v1h-1zM2 15h1v1h-1zM23 15h1v1h-1zM3 16h1v1h-1zM22 16h1v1h-1zM4 17h18v1h-18z"],
                ["#c9c6ea", "M9 2h5v1h-5zM8 3h4v1h-4zM7 4h3v1h-3zM7 5h2v1h-2zM6 6h2v1h-2zM18 6h2v1h-2zM4 7h3v1h-3zM18 7h2v1h-2zM3 8h2v1h-2z"],
                ["#a19dcd", "M14 2h2v1h-2zM12 3h5v1h-5zM10 4h8v1h-8zM9 5h9v1h-9zM8 6h10v1h-10zM20 6h2v1h-2zM7 7h1v1h-1zM10 7h4v1h-4zM16 7h2v1h-2zM20 7h3v1h-3zM5 8h1v1h-1zM10 8h4v1h-4zM18 8h4v1h-4zM2 9h4v1h-4zM10 9h4v1h-4zM18 9h2v1h-2zM2 10h4v1h-4zM10 10h4v1h-4zM2 11h5v1h-5zM9 11h5v1h-5zM2 12h4v1h-4z"],
                ["#4a4578", "M8 7h2v1h-2zM14 7h2v1h-2zM6 8h2v1h-2zM16 8h2v1h-2z"],
                ["#15122a", "M8 8h2v1h-2zM14 8h2v1h-2zM6 9h2v1h-2zM9 9h1v1h-1zM14 9h1v1h-1zM16 9h2v1h-2zM6 10h4v1h-4zM14 10h4v1h-4zM7 11h2v1h-2zM15 11h2v1h-2zM11 13h3v1h-3zM10 14h1v1h-1zM14 14h1v1h-1z"],
                ["#7d78ae", "M22 8h2v1h-2zM20 9h4v1h-4zM18 10h7v1h-7zM14 11h1v1h-1zM17 11h8v1h-8zM6 12h19v1h-19zM2 13h9v1h-9zM14 13h10v1h-10zM3 14h2v1h-2zM8 14h2v1h-2zM13 14h1v1h-1zM18 14h2v1h-2zM23 14h1v1h-1z"],
                ["#ffffff", "M8 9h1v1h-1zM15 9h1v1h-1z"],
                ["#5b568a", "M2 14h1v1h-1zM5 14h3v1h-3zM11 14h2v1h-2zM15 14h3v1h-3zM20 14h3v1h-3zM3 15h20v1h-20zM4 16h18v1h-18z"],
                ["#4aa3bd", "M5 18h1v1h-1zM15 19h1v1h-1zM10 21h1v1h-1zM20 22h1v1h-1z"],
                ["#8be0e6", "M5 19h1v1h-1zM15 20h1v1h-1zM10 22h1v1h-1zM20 23h1v1h-1z"]
            ]
        },
        {
            id: "isaac", name: "Isaac", group: "Games", source: "The Binding of Isaac", viewBox: 26,
            layers: [
                ["#140606", "M9 2h8v1h-8zM6 3h3v1h-3zM17 3h3v1h-3zM4 4h2v1h-2zM20 4h2v1h-2zM3 5h1v1h-1zM22 5h1v1h-1zM2 6h1v1h-1zM7 6h2v1h-2zM17 6h2v1h-2zM23 6h1v1h-1zM2 7h1v1h-1zM5 7h3v1h-3zM18 7h3v1h-3zM23 7h1v1h-1zM1 8h1v1h-1zM4 8h2v1h-2zM20 8h2v1h-2zM24 8h1v1h-1zM1 9h1v1h-1zM24 9h1v1h-1zM1 10h1v1h-1zM5 10h4v1h-4zM17 10h4v1h-4zM24 10h1v1h-1zM1 11h1v1h-1zM4 11h1v1h-1zM7 11h3v1h-3zM16 11h1v1h-1zM19 11h3v1h-3zM24 11h1v1h-1zM1 12h1v1h-1zM4 12h1v1h-1zM7 12h3v1h-3zM16 12h1v1h-1zM19 12h3v1h-3zM24 12h1v1h-1zM1 13h1v1h-1zM4 13h6v1h-6zM16 13h6v1h-6zM24 13h1v1h-1zM1 14h1v1h-1zM4 14h4v1h-4zM9 14h1v1h-1zM16 14h4v1h-4zM21 14h1v1h-1zM24 14h1v1h-1zM1 15h1v1h-1zM5 15h4v1h-4zM17 15h4v1h-4zM24 15h1v1h-1zM1 16h1v1h-1zM24 16h1v1h-1zM1 17h1v1h-1zM11 17h4v1h-4zM24 17h1v1h-1zM2 18h1v1h-1zM10 18h1v1h-1zM15 18h1v1h-1zM23 18h1v1h-1zM2 19h1v1h-1zM9 19h1v1h-1zM16 19h1v1h-1zM23 19h1v1h-1zM3 20h1v1h-1zM9 20h8v1h-8zM22 20h1v1h-1zM4 21h2v1h-2zM20 21h2v1h-2zM6 22h3v1h-3zM17 22h3v1h-3zM9 23h8v1h-8z"],
                ["#cf9c9b", "M9 3h8v1h-8zM6 4h2v1h-2zM18 4h2v1h-2zM4 5h2v1h-2zM20 5h2v1h-2zM3 6h2v1h-2zM21 6h2v1h-2zM3 7h1v1h-1zM22 7h1v1h-1zM2 8h1v1h-1zM23 8h1v1h-1zM2 9h1v1h-1zM23 9h1v1h-1zM2 10h1v1h-1zM23 10h1v1h-1zM2 11h1v1h-1zM23 11h1v1h-1zM2 12h1v1h-1zM23 12h1v1h-1zM2 13h1v1h-1zM23 13h1v1h-1zM2 14h1v1h-1zM23 14h1v1h-1zM2 15h1v1h-1zM23 15h1v1h-1zM2 16h1v1h-1zM3 17h1v1h-1zM22 17h1v1h-1zM3 18h1v1h-1zM22 18h1v1h-1zM4 19h1v1h-1zM21 19h1v1h-1zM9 21h8v1h-8z"],
                ["#f2dcdb", "M8 4h7v1h-7zM6 5h5v1h-5zM5 6h2v1h-2zM4 7h1v1h-1zM3 8h1v1h-1zM3 9h1v1h-1z"],
                ["#e3c6c5", "M15 4h3v1h-3zM11 5h9v1h-9zM9 6h8v1h-8zM19 6h2v1h-2zM8 7h10v1h-10zM21 7h1v1h-1zM6 8h14v1h-14zM22 8h1v1h-1zM4 9h19v1h-19zM3 10h2v1h-2zM9 10h8v1h-8zM21 10h2v1h-2zM3 11h1v1h-1zM10 11h6v1h-6zM22 11h1v1h-1zM3 12h1v1h-1zM10 12h6v1h-6zM22 12h1v1h-1zM3 13h1v1h-1zM10 13h6v1h-6zM22 13h1v1h-1zM3 14h1v1h-1zM10 14h6v1h-6zM22 14h1v1h-1zM3 15h2v1h-2zM9 15h8v1h-8zM21 15h2v1h-2zM3 16h2v1h-2zM9 16h8v1h-8zM21 16h2v1h-2zM4 17h1v1h-1zM9 17h2v1h-2zM15 17h2v1h-2zM21 17h1v1h-1zM4 18h1v1h-1zM9 18h1v1h-1zM16 18h1v1h-1zM21 18h1v1h-1z"],
                ["#ffffff", "M5 11h2v1h-2zM17 11h2v1h-2zM5 12h2v1h-2zM17 12h2v1h-2zM8 14h1v1h-1zM20 14h1v1h-1zM11 18h4v1h-4z"],
                ["#68989c", "M5 16h1v1h-1zM20 16h1v1h-1zM5 17h1v1h-1zM20 17h1v1h-1zM5 18h1v1h-1zM20 18h1v1h-1zM5 19h1v1h-1zM20 19h1v1h-1zM5 20h1v1h-1zM20 20h1v1h-1z"],
                ["#f2fbfc", "M6 16h2v1h-2zM18 16h2v1h-2zM7 17h1v1h-1zM18 17h1v1h-1zM6 20h2v1h-2zM18 20h2v1h-2zM7 21h1v1h-1zM18 21h1v1h-1z"],
                ["#9cc8cc", "M8 16h1v1h-1zM17 16h1v1h-1zM6 17h1v1h-1zM8 17h1v1h-1zM17 17h1v1h-1zM19 17h1v1h-1zM6 18h3v1h-3zM17 18h3v1h-3zM6 19h3v1h-3zM17 19h3v1h-3zM8 20h1v1h-1zM17 20h1v1h-1zM6 21h1v1h-1zM8 21h1v1h-1zM17 21h1v1h-1zM19 21h1v1h-1z"],
                ["#b97371", "M23 16h1v1h-1zM2 17h1v1h-1zM23 17h1v1h-1zM3 19h1v1h-1zM22 19h1v1h-1zM4 20h1v1h-1zM21 20h1v1h-1zM9 22h8v1h-8z"],
                ["#7d2b30", "M10 19h6v1h-6z"]
            ]
        },
        {
            id: "companioncube", name: "Companion Cube · Portal", group: "Games", source: "Portal", viewBox: 26,
            layers: [
                ["#1a1b20", "M4 4h17v1h-17zM3 5h1v1h-1zM21 5h1v1h-1zM3 6h1v1h-1zM21 6h1v1h-1zM3 8h1v1h-1zM21 8h1v1h-1zM3 9h1v1h-1zM21 9h1v1h-1zM3 10h1v1h-1zM21 10h1v1h-1zM3 11h1v1h-1zM21 11h1v1h-1zM3 12h1v1h-1zM21 12h1v1h-1zM4 13h1v1h-1zM20 13h1v1h-1zM4 14h1v1h-1zM20 14h1v1h-1zM4 15h1v1h-1zM20 15h1v1h-1zM4 16h1v1h-1zM20 16h1v1h-1zM4 17h1v1h-1zM20 17h1v1h-1zM3 18h1v1h-1zM21 18h1v1h-1zM3 19h1v1h-1zM21 19h1v1h-1zM3 20h1v1h-1zM21 20h1v1h-1zM3 21h1v1h-1zM21 21h1v1h-1zM3 22h1v1h-1zM9 22h7v1h-7zM21 22h1v1h-1zM4 23h5v1h-5zM16 23h5v1h-5z"],
                ["#e6e8ec", "M4 5h5v1h-5zM16 5h5v1h-5z"],
                ["#9da0aa", "M9 5h1v1h-1zM15 5h1v1h-1zM9 6h1v1h-1zM15 6h1v1h-1zM9 7h1v1h-1zM15 7h1v1h-1z"],
                ["#6c6f79", "M10 5h2v1h-2zM13 5h2v1h-2zM10 7h2v1h-2zM13 7h2v1h-2z"],
                ["#ef96c0", "M12 5h1v1h-1zM12 6h1v1h-1zM12 7h1v1h-1z"],
                ["#cacdd5", "M4 6h5v1h-5zM16 6h5v1h-5z"],
                ["#4b4e57", "M10 6h2v1h-2zM13 6h2v1h-2z"],
                ["#f7f8fa", "M4 7h5v1h-5zM16 7h5v1h-5z"],
                ["#f3f4f7", "M4 8h5v1h-5zM4 9h1v1h-1zM4 10h1v1h-1z"],
                ["#b2b5be", "M9 8h1v1h-1zM15 8h1v1h-1zM20 8h1v1h-1zM9 9h1v1h-1zM15 9h1v1h-1zM8 10h1v1h-1zM5 11h2v1h-2zM18 11h2v1h-2zM4 12h2v1h-2zM19 12h1v1h-1zM4 18h2v1h-2zM19 18h1v1h-1zM5 19h2v1h-2zM18 19h2v1h-2zM7 20h1v1h-1zM4 21h2v1h-2zM9 21h1v1h-1zM15 21h1v1h-1z"],
                ["#666972", "M10 8h2v1h-2zM13 8h2v1h-2zM10 9h2v1h-2zM13 9h2v1h-2zM9 10h1v1h-1zM15 10h2v1h-2zM7 11h1v1h-1zM17 11h1v1h-1zM6 12h1v1h-1zM18 12h1v1h-1zM5 13h1v1h-1zM19 13h1v1h-1zM5 14h1v1h-1zM19 14h1v1h-1zM5 16h1v1h-1zM19 16h1v1h-1zM5 17h1v1h-1zM19 17h1v1h-1zM6 18h1v1h-1zM18 18h1v1h-1zM7 19h1v1h-1zM17 19h1v1h-1zM8 20h2v1h-2zM15 20h2v1h-2zM10 21h2v1h-2zM13 21h2v1h-2z"],
                ["#e27eb0", "M12 8h1v1h-1zM12 9h1v1h-1zM12 10h1v1h-1zM5 15h2v1h-2zM18 15h2v1h-2zM12 20h1v1h-1zM12 21h1v1h-1z"],
                ["#dadce0", "M16 8h4v1h-4zM5 9h4v1h-4zM16 9h4v1h-4zM5 10h3v1h-3zM17 10h3v1h-3zM4 11h1v1h-1zM4 19h1v1h-1zM4 20h3v1h-3zM17 20h3v1h-3zM6 21h3v1h-3zM16 21h3v1h-3z"],
                ["#858892", "M20 9h1v1h-1zM20 10h1v1h-1zM20 11h1v1h-1zM20 12h1v1h-1zM20 18h1v1h-1zM20 19h1v1h-1zM20 20h1v1h-1zM19 21h2v1h-2zM4 22h5v1h-5zM16 22h5v1h-5z"],
                ["#292b32", "M10 10h2v1h-2zM13 10h2v1h-2zM9 11h1v1h-1zM15 11h1v1h-1zM8 12h1v1h-1zM16 12h1v1h-1zM7 13h1v1h-1zM17 13h1v1h-1zM7 14h1v1h-1zM17 14h1v1h-1zM7 15h1v1h-1zM17 15h1v1h-1zM7 16h1v1h-1zM7 17h1v1h-1zM8 18h1v1h-1zM9 19h1v1h-1zM10 20h2v1h-2zM13 20h2v1h-2z"],
                ["#43464e", "M8 11h1v1h-1zM16 11h1v1h-1zM7 12h1v1h-1zM17 12h1v1h-1zM6 13h1v1h-1zM18 13h1v1h-1zM6 14h1v1h-1zM18 14h1v1h-1zM6 16h1v1h-1zM18 16h1v1h-1zM6 17h1v1h-1zM18 17h1v1h-1zM7 18h1v1h-1zM17 18h1v1h-1zM8 19h1v1h-1zM16 19h1v1h-1z"],
                ["#f5f4f6", "M10 11h5v1h-5zM9 12h1v1h-1zM12 12h1v1h-1zM15 12h1v1h-1zM8 13h1v1h-1zM16 13h1v1h-1zM8 14h1v1h-1zM16 14h1v1h-1zM8 15h2v1h-2zM15 15h2v1h-2zM8 16h3v1h-3zM14 16h3v1h-3zM8 17h4v1h-4zM13 17h3v1h-3zM9 18h6v1h-6zM10 19h5v1h-5z"],
                ["#eb4e98", "M10 12h2v1h-2zM13 12h2v1h-2zM9 13h1v1h-1zM11 13h4v1h-4zM9 14h6v1h-6zM10 15h3v1h-3zM11 16h1v1h-1z"],
                ["#ffbadb", "M10 13h1v1h-1z"],
                ["#b63472", "M15 13h1v1h-1zM15 14h1v1h-1zM13 15h2v1h-2zM12 16h2v1h-2zM12 17h1v1h-1z"],
                ["#d4d5dd", "M17 16h1v1h-1zM16 17h2v1h-2zM15 18h2v1h-2zM15 19h1v1h-1z"]
            ]
        },
        {
            id: "nurgling", name: "Nurgling", group: "Warhammer 40K", source: "Chaos", viewBox: 26,
            layers: [
                ["#1d2414", "M16 1h2v1h-2zM15 2h1v1h-1zM18 2h1v1h-1zM14 3h1v1h-1zM18 3h1v1h-1zM14 4h1v1h-1zM18 4h1v1h-1zM8 5h7v1h-7zM18 5h2v1h-2zM6 6h2v1h-2zM18 6h2v1h-2zM5 7h1v1h-1zM21 7h1v1h-1zM4 8h1v1h-1zM21 8h1v1h-1zM4 9h1v1h-1zM21 9h1v1h-1zM4 10h1v1h-1zM21 10h1v1h-1zM4 11h1v1h-1zM6 11h1v1h-1zM19 11h1v1h-1zM21 11h1v1h-1zM4 12h1v1h-1zM6 12h1v1h-1zM19 12h1v1h-1zM21 12h1v1h-1zM5 13h2v1h-2zM19 13h2v1h-2zM3 14h1v1h-1zM6 14h1v1h-1zM19 14h1v1h-1zM22 14h1v1h-1zM2 15h1v1h-1zM6 15h1v1h-1zM19 15h1v1h-1zM23 15h1v1h-1zM2 16h1v1h-1zM6 16h1v1h-1zM19 16h1v1h-1zM23 16h1v1h-1zM2 17h5v1h-5zM20 17h4v1h-4zM5 18h1v1h-1zM20 18h1v1h-1zM5 19h1v1h-1zM20 19h1v1h-1zM5 20h1v1h-1zM20 20h1v1h-1zM5 21h1v1h-1zM20 21h1v1h-1zM6 22h1v1h-1zM19 22h1v1h-1zM5 23h1v1h-1zM8 23h1v1h-1zM17 23h1v1h-1zM20 23h1v1h-1zM4 24h1v1h-1zM8 24h1v1h-1zM11 24h4v1h-4zM17 24h1v1h-1zM21 24h1v1h-1zM4 25h5v1h-5zM17 25h5v1h-5z"],
                ["#ece8cc", "M16 2h1v1h-1zM15 3h1v1h-1z"],
                ["#bfc2a6", "M17 2h1v1h-1zM16 3h1v1h-1zM15 4h1v1h-1z"],
                ["#7c887a", "M17 3h1v1h-1zM16 4h1v1h-1zM17 5h1v1h-1z"],
                ["#4a564c", "M17 4h1v1h-1zM15 5h2v1h-2z"],
                ["#d6e290", "M8 6h8v1h-8zM6 7h1v1h-1zM12 7h4v1h-4zM5 8h1v1h-1zM5 9h1v1h-1zM5 10h1v1h-1zM4 14h1v1h-1zM3 15h1v1h-1zM11 16h4v1h-4zM9 17h2v1h-2zM17 17h2v1h-2zM8 18h2v1h-2zM12 18h2v1h-2zM19 18h1v1h-1zM7 19h1v1h-1zM5 24h1v1h-1z"],
                ["#b2c466", "M16 6h2v1h-2zM11 8h4v1h-4zM10 9h2v1h-2zM14 9h2v1h-2zM10 10h6v1h-6zM5 11h1v1h-1zM9 11h8v1h-8zM5 12h1v1h-1zM5 14h1v1h-1zM21 14h1v1h-1zM4 15h2v1h-2zM20 15h2v1h-2zM3 16h2v1h-2zM7 16h4v1h-4zM15 16h4v1h-4zM21 16h2v1h-2zM7 17h2v1h-2zM19 17h1v1h-1zM6 18h2v1h-2zM14 18h1v1h-1zM18 18h1v1h-1zM6 19h1v1h-1zM8 19h7v1h-7zM6 20h2v1h-2zM9 20h1v1h-1zM11 20h4v1h-4zM7 21h12v1h-12zM9 22h8v1h-8zM6 23h1v1h-1zM19 23h1v1h-1zM6 24h1v1h-1zM19 24h1v1h-1z"],
                ["#4f6026", "M7 7h2v1h-2zM18 7h2v1h-2zM10 8h1v1h-1zM15 8h1v1h-1zM12 9h2v1h-2zM7 15h1v1h-1zM18 15h1v1h-1zM10 20h1v1h-1zM19 21h1v1h-1zM7 22h1v1h-1zM18 22h1v1h-1zM9 23h8v1h-8z"],
                ["#f2f7c8", "M9 7h3v1h-3zM16 7h2v1h-2zM11 17h6v1h-6zM10 18h2v1h-2z"],
                ["#7f9442", "M20 7h1v1h-1zM20 8h1v1h-1zM20 9h1v1h-1zM20 10h1v1h-1zM20 11h1v1h-1zM20 12h1v1h-1zM20 14h1v1h-1zM22 15h1v1h-1zM5 16h1v1h-1zM20 16h1v1h-1zM15 20h1v1h-1zM19 20h1v1h-1zM6 21h1v1h-1zM8 22h1v1h-1zM17 22h1v1h-1zM7 23h1v1h-1zM18 23h1v1h-1zM7 24h1v1h-1zM18 24h1v1h-1zM20 24h1v1h-1z"],
                ["#edf56a", "M6 8h1v1h-1zM9 8h1v1h-1zM16 8h1v1h-1zM19 8h1v1h-1zM6 9h1v1h-1zM9 9h1v1h-1zM16 9h1v1h-1zM19 9h1v1h-1z"],
                ["#12140c", "M7 8h1v1h-1zM17 8h1v1h-1zM7 9h2v1h-2zM17 9h2v1h-2z"],
                ["#ffffff", "M8 8h1v1h-1zM18 8h1v1h-1z"],
                ["#a8be3a", "M6 10h4v1h-4zM16 10h4v1h-4z"],
                ["#230a12", "M7 11h2v1h-2zM17 11h2v1h-2zM7 12h1v1h-1zM9 12h1v1h-1zM11 12h4v1h-4zM16 12h1v1h-1zM18 12h1v1h-1zM7 13h1v1h-1zM12 13h2v1h-2zM18 13h1v1h-1zM7 14h1v1h-1zM9 14h2v1h-2zM12 14h2v1h-2zM15 14h2v1h-2zM18 14h1v1h-1zM8 15h10v1h-10z"],
                ["#fff6dc", "M8 12h1v1h-1zM10 12h1v1h-1zM15 12h1v1h-1zM17 12h1v1h-1zM11 14h1v1h-1zM14 14h1v1h-1z"],
                ["#5c1f2e", "M8 13h4v1h-4zM14 13h4v1h-4z"],
                ["#d4c294", "M8 14h1v1h-1zM17 14h1v1h-1z"],
                ["#9e3c52", "M15 18h1v1h-1zM15 19h1v1h-1zM19 19h1v1h-1zM16 20h3v1h-3z"],
                ["#f4ff70", "M16 18h1v1h-1zM16 19h1v1h-1z"],
                ["#a6ce38", "M17 18h1v1h-1zM17 19h2v1h-2zM8 20h1v1h-1z"]
            ]
        },
        {
            id: "hollowknight", name: "Hollow Knight", group: "Games", source: "Hollow Knight", viewBox: 26,
            layers: [
                ["#14151e", "M5 1h3v1h-3zM18 1h3v1h-3zM4 2h1v1h-1zM7 2h1v1h-1zM18 2h1v1h-1zM21 2h1v1h-1zM2 3h2v1h-2zM7 3h1v1h-1zM18 3h1v1h-1zM22 3h2v1h-2zM2 4h1v1h-1zM6 4h1v1h-1zM19 4h1v1h-1zM23 4h1v1h-1zM2 5h1v1h-1zM6 5h1v1h-1zM19 5h1v1h-1zM23 5h1v1h-1zM3 6h1v1h-1zM6 6h1v1h-1zM19 6h1v1h-1zM22 6h1v1h-1zM3 7h1v1h-1zM7 7h12v1h-12zM22 7h1v1h-1zM4 8h1v1h-1zM21 8h1v1h-1zM4 9h1v1h-1zM21 9h1v1h-1zM3 10h1v1h-1zM22 10h1v1h-1zM3 11h1v1h-1zM22 11h1v1h-1zM3 12h1v1h-1zM22 12h1v1h-1zM3 13h1v1h-1zM22 13h1v1h-1zM3 14h1v1h-1zM22 14h1v1h-1zM4 15h1v1h-1zM21 15h1v1h-1zM5 16h1v1h-1zM20 16h1v1h-1zM6 17h14v1h-14zM7 18h2v1h-2zM17 18h2v1h-2zM6 19h1v1h-1zM19 19h1v1h-1zM5 20h1v1h-1zM20 20h1v1h-1zM5 21h1v1h-1zM20 21h1v1h-1zM5 22h1v1h-1zM14 22h1v1h-1zM20 22h1v1h-1zM5 23h1v1h-1zM7 23h1v1h-1zM10 23h1v1h-1zM17 23h1v1h-1zM19 23h2v1h-2zM10 24h1v1h-1zM17 24h1v1h-1zM11 25h2v1h-2zM15 25h2v1h-2z"],
                ["#ffffff", "M5 2h1v1h-1zM20 2h1v1h-1zM4 3h1v1h-1zM21 3h1v1h-1zM3 4h1v1h-1zM22 4h1v1h-1zM3 5h1v1h-1zM22 5h1v1h-1zM4 6h1v1h-1zM21 6h1v1h-1zM4 7h1v1h-1zM21 7h1v1h-1zM5 8h1v1h-1zM20 8h1v1h-1zM5 9h1v1h-1zM4 10h1v1h-1zM4 11h1v1h-1zM8 11h1v1h-1zM16 11h1v1h-1zM4 12h1v1h-1zM4 13h1v1h-1z"],
                ["#f1f0f5", "M6 2h1v1h-1zM19 2h1v1h-1zM5 3h1v1h-1zM20 3h1v1h-1zM4 4h1v1h-1zM21 4h1v1h-1zM4 5h1v1h-1zM21 5h1v1h-1zM5 6h1v1h-1zM20 6h1v1h-1zM5 7h1v1h-1zM20 7h1v1h-1zM6 8h14v1h-14zM6 9h14v1h-14zM5 10h3v1h-3zM10 10h6v1h-6zM18 10h2v1h-2zM5 11h2v1h-2zM11 11h4v1h-4zM19 11h1v1h-1zM5 12h2v1h-2zM11 12h4v1h-4zM19 12h1v1h-1zM5 13h2v1h-2zM11 13h4v1h-4zM19 13h1v1h-1zM5 14h3v1h-3zM10 14h6v1h-6zM18 14h2v1h-2zM6 15h13v1h-13z"],
                ["#d5d7e3", "M6 3h1v1h-1zM19 3h1v1h-1zM5 4h1v1h-1zM20 4h1v1h-1zM5 5h1v1h-1zM20 5h1v1h-1zM6 7h1v1h-1zM19 7h1v1h-1zM20 9h1v1h-1zM20 10h1v1h-1zM20 11h1v1h-1zM20 12h1v1h-1zM20 13h1v1h-1zM4 14h1v1h-1zM5 15h1v1h-1zM6 16h1v1h-1z"],
                ["#060609", "M8 10h2v1h-2zM16 10h2v1h-2zM7 11h1v1h-1zM9 11h2v1h-2zM15 11h1v1h-1zM17 11h2v1h-2zM7 12h4v1h-4zM15 12h4v1h-4zM7 13h4v1h-4zM15 13h4v1h-4zM8 14h2v1h-2zM16 14h2v1h-2z"],
                ["#9fa5ba", "M21 10h1v1h-1zM21 11h1v1h-1zM21 12h1v1h-1zM21 13h1v1h-1zM20 14h2v1h-2zM19 15h2v1h-2zM7 16h13v1h-13z"],
                ["#2e3446", "M9 18h8v1h-8zM10 19h1v1h-1zM13 19h1v1h-1zM15 19h1v1h-1zM17 19h2v1h-2zM9 20h1v1h-1zM14 20h1v1h-1zM17 20h1v1h-1zM19 20h1v1h-1zM8 21h1v1h-1zM13 21h2v1h-2zM17 21h1v1h-1zM8 22h1v1h-1zM12 22h1v1h-1zM15 22h1v1h-1zM18 22h1v1h-1zM6 23h1v1h-1z"],
                ["#6c7692", "M7 19h2v1h-2zM6 20h2v1h-2zM12 20h1v1h-1zM16 20h1v1h-1zM6 21h1v1h-1zM9 21h1v1h-1zM11 21h1v1h-1zM15 21h1v1h-1zM6 22h1v1h-1zM10 22h1v1h-1z"],
                ["#4d556e", "M9 19h1v1h-1zM11 19h2v1h-2zM14 19h1v1h-1zM16 19h1v1h-1zM8 20h1v1h-1zM10 20h2v1h-2zM13 20h1v1h-1zM15 20h1v1h-1zM18 20h1v1h-1zM7 21h1v1h-1zM10 21h1v1h-1zM12 21h1v1h-1zM16 21h1v1h-1zM18 21h2v1h-2zM7 22h1v1h-1zM11 22h1v1h-1zM16 22h1v1h-1zM19 22h1v1h-1z"],
                ["#1f2330", "M9 22h1v1h-1zM13 22h1v1h-1zM17 22h1v1h-1zM13 23h2v1h-2z"],
                ["#31374a", "M11 23h2v1h-2zM15 23h2v1h-2zM11 24h1v1h-1zM16 24h1v1h-1z"],
                ["#1f2432", "M12 24h1v1h-1zM15 24h1v1h-1z"]
            ]
        },
        {
            id: "frog", name: "Frog", group: "Originals", source: "", viewBox: 20,
            layers: [
                ["#173018", "M4 7h3v1h-3zM13 7h3v1h-3zM3 8h1v1h-1zM7 8h1v1h-1zM12 8h1v1h-1zM16 8h1v1h-1zM2 9h1v1h-1zM8 9h4v1h-4zM17 9h1v1h-1zM2 10h1v1h-1zM17 10h1v1h-1zM2 11h1v1h-1zM17 11h1v1h-1zM2 12h1v1h-1zM17 12h1v1h-1zM2 13h1v1h-1zM17 13h1v1h-1zM2 14h1v1h-1zM17 14h1v1h-1zM3 15h1v1h-1zM16 15h1v1h-1zM3 16h1v1h-1zM16 16h1v1h-1zM2 17h1v1h-1zM5 17h1v1h-1zM14 17h1v1h-1zM17 17h1v1h-1zM2 18h1v1h-1zM6 18h1v1h-1zM13 18h1v1h-1zM17 18h1v1h-1zM3 19h14v1h-14z"],
                ["#f6f6ee", "M4 8h3v1h-3zM13 8h3v1h-3zM3 9h1v1h-1zM6 9h2v1h-2zM12 9h1v1h-1zM15 9h2v1h-2zM3 10h1v1h-1zM6 10h2v1h-2zM12 10h1v1h-1zM15 10h2v1h-2zM4 11h3v1h-3zM13 11h3v1h-3z"],
                ["#101010", "M4 9h2v1h-2zM13 9h2v1h-2zM4 10h2v1h-2zM13 10h2v1h-2z"],
                ["#58b648", "M8 10h4v1h-4zM3 11h1v1h-1zM7 11h2v1h-2zM11 11h2v1h-2zM16 11h1v1h-1zM3 12h6v1h-6zM11 12h6v1h-6zM3 13h1v1h-1zM5 13h10v1h-10zM16 13h1v1h-1zM3 14h2v1h-2zM6 14h8v1h-8zM15 14h2v1h-2zM4 15h2v1h-2zM14 15h2v1h-2zM4 16h3v1h-3zM13 16h3v1h-3zM3 17h1v1h-1zM16 17h1v1h-1zM4 18h1v1h-1zM15 18h1v1h-1z"],
                ["#86d264", "M9 11h2v1h-2zM9 12h2v1h-2z"],
                ["#2f6e2b", "M4 13h1v1h-1zM15 13h1v1h-1z"],
                ["#1d3a1c", "M5 14h1v1h-1zM14 14h1v1h-1zM6 15h8v1h-8z"],
                ["#d8e7a0", "M7 16h6v1h-6zM6 17h8v1h-8zM7 18h6v1h-6z"],
                ["#3c8a36", "M4 17h1v1h-1zM15 17h1v1h-1zM3 18h1v1h-1zM5 18h1v1h-1zM14 18h1v1h-1zM16 18h1v1h-1z"]
            ]
        },
        {
            id: "necronwarrior", name: "Necron Warrior", group: "Warhammer 40K", source: "Necrons", viewBox: 26,
            layers: [
                ["#1d2328", "M7 0h12v1h-12zM6 1h1v1h-1zM19 1h1v1h-1zM5 2h1v1h-1zM19 2h2v1h-2zM5 3h1v1h-1zM20 3h1v1h-1zM4 4h1v1h-1zM21 4h1v1h-1zM4 5h1v1h-1zM21 5h1v1h-1zM4 6h1v1h-1zM21 6h1v1h-1zM4 7h1v1h-1zM21 7h1v1h-1zM3 8h1v1h-1zM22 8h1v1h-1zM3 9h1v1h-1zM22 9h1v1h-1zM3 10h1v1h-1zM22 10h1v1h-1zM3 11h1v1h-1zM22 11h1v1h-1zM3 12h1v1h-1zM22 12h1v1h-1zM3 13h1v1h-1zM22 13h1v1h-1zM4 14h1v1h-1zM21 14h1v1h-1zM5 15h1v1h-1zM20 15h1v1h-1zM3 16h2v1h-2zM6 16h1v1h-1zM19 16h1v1h-1zM21 16h2v1h-2zM2 17h1v1h-1zM5 17h1v1h-1zM7 17h1v1h-1zM18 17h1v1h-1zM20 17h1v1h-1zM23 17h1v1h-1zM2 18h1v1h-1zM5 18h1v1h-1zM7 18h1v1h-1zM18 18h1v1h-1zM20 18h1v1h-1zM23 18h1v1h-1zM1 19h1v1h-1zM4 19h1v1h-1zM7 19h1v1h-1zM18 19h1v1h-1zM21 19h1v1h-1zM24 19h1v1h-1zM1 20h1v1h-1zM4 20h1v1h-1zM6 20h1v1h-1zM8 20h1v1h-1zM17 20h1v1h-1zM19 20h1v1h-1zM21 20h1v1h-1zM24 20h1v1h-1zM1 21h1v1h-1zM4 21h1v1h-1zM6 21h1v1h-1zM8 21h1v1h-1zM17 21h1v1h-1zM19 21h1v1h-1zM21 21h1v1h-1zM24 21h1v1h-1zM1 22h1v1h-1zM4 22h1v1h-1zM6 22h1v1h-1zM8 22h1v1h-1zM17 22h1v1h-1zM19 22h1v1h-1zM21 22h1v1h-1zM24 22h1v1h-1zM1 23h1v1h-1zM4 23h2v1h-2zM8 23h10v1h-10zM20 23h2v1h-2zM24 23h1v1h-1zM0 24h1v1h-1zM5 24h1v1h-1zM8 24h1v1h-1zM10 24h1v1h-1zM15 24h1v1h-1zM17 24h1v1h-1zM20 24h1v1h-1zM25 24h1v1h-1zM0 25h1v1h-1zM6 25h5v1h-5zM15 25h5v1h-5zM25 25h1v1h-1z"],
                ["#c4ccd3", "M7 1h1v1h-1zM9 1h2v1h-2zM7 2h4v1h-4zM7 3h3v1h-3zM12 3h2v1h-2zM7 4h3v1h-3zM12 4h2v1h-2zM7 5h2v1h-2zM12 5h2v1h-2zM7 6h1v1h-1zM4 8h1v1h-1zM21 8h1v1h-1zM6 9h2v1h-2zM18 9h2v1h-2zM6 10h1v1h-1zM9 10h2v1h-2zM15 10h2v1h-2zM19 10h1v1h-1zM9 11h1v1h-1zM12 11h2v1h-2zM16 11h1v1h-1zM11 12h4v1h-4zM4 13h1v1h-1zM12 13h2v1h-2zM21 13h1v1h-1zM5 14h2v1h-2zM11 14h1v1h-1zM14 14h1v1h-1zM19 14h2v1h-2zM7 15h1v1h-1zM18 15h1v1h-1zM8 16h2v1h-2zM16 16h2v1h-2zM12 17h2v1h-2zM8 18h1v1h-1zM10 18h1v1h-1zM12 18h2v1h-2zM15 18h1v1h-1zM17 18h1v1h-1zM10 21h6v1h-6zM12 22h2v1h-2zM2 24h2v1h-2zM22 24h2v1h-2zM11 25h1v1h-1z"],
                ["#eef3f5", "M8 1h1v1h-1zM12 1h2v1h-2zM12 2h2v1h-2zM4 9h2v1h-2zM20 9h2v1h-2zM7 10h2v1h-2zM17 10h2v1h-2zM10 11h2v1h-2zM14 11h2v1h-2zM6 15h1v1h-1zM19 15h1v1h-1z"],
                ["#3a434b", "M11 1h1v1h-1zM14 1h1v1h-1zM16 1h1v1h-1zM11 2h1v1h-1zM14 2h1v1h-1zM17 2h1v1h-1zM11 3h1v1h-1zM14 3h1v1h-1zM16 3h1v1h-1zM11 4h1v1h-1zM14 4h2v1h-2zM11 5h1v1h-1zM14 5h1v1h-1zM5 6h1v1h-1zM11 6h1v1h-1zM14 6h1v1h-1zM20 6h1v1h-1zM5 7h1v1h-1zM11 7h1v1h-1zM14 7h1v1h-1zM20 7h1v1h-1zM6 8h3v1h-3zM11 8h1v1h-1zM14 8h1v1h-1zM17 8h3v1h-3zM9 9h3v1h-3zM14 9h3v1h-3zM8 17h1v1h-1zM17 17h1v1h-1zM3 18h1v1h-1zM22 18h1v1h-1zM2 20h1v1h-1zM23 20h1v1h-1zM2 22h1v1h-1zM9 22h1v1h-1zM16 22h1v1h-1zM23 22h1v1h-1zM6 24h1v1h-1zM11 24h4v1h-4zM19 24h1v1h-1z"],
                ["#8e99a4", "M15 1h1v1h-1zM18 1h1v1h-1zM6 2h1v1h-1zM15 2h2v1h-2zM6 3h1v1h-1zM10 3h1v1h-1zM15 3h1v1h-1zM17 3h3v1h-3zM6 4h1v1h-1zM10 4h1v1h-1zM16 4h3v1h-3zM6 5h1v1h-1zM9 5h2v1h-2zM17 5h2v1h-2zM6 6h1v1h-1zM8 6h3v1h-3zM12 6h2v1h-2zM18 6h1v1h-1zM7 7h3v1h-3zM12 7h2v1h-2zM4 10h1v1h-1zM21 10h1v1h-1zM4 12h1v1h-1zM21 12h1v1h-1zM11 13h1v1h-1zM14 13h1v1h-1zM10 14h1v1h-1zM15 14h1v1h-1zM8 15h3v1h-3zM15 15h3v1h-3zM7 16h1v1h-1zM10 16h1v1h-1zM15 16h1v1h-1zM18 16h1v1h-1zM3 17h1v1h-1zM9 17h3v1h-3zM14 17h3v1h-3zM22 17h1v1h-1zM2 19h1v1h-1zM8 19h1v1h-1zM10 19h1v1h-1zM12 19h2v1h-2zM15 19h1v1h-1zM17 19h1v1h-1zM23 19h1v1h-1zM7 20h1v1h-1zM10 20h1v1h-1zM12 20h2v1h-2zM15 20h1v1h-1zM18 20h1v1h-1zM2 21h1v1h-1zM9 21h1v1h-1zM16 21h1v1h-1zM23 21h1v1h-1zM10 22h2v1h-2zM14 22h2v1h-2zM2 23h1v1h-1zM6 23h1v1h-1zM19 23h1v1h-1zM23 23h1v1h-1zM1 24h1v1h-1zM4 24h1v1h-1zM21 24h1v1h-1zM24 24h1v1h-1zM2 25h3v1h-3zM12 25h2v1h-2zM21 25h3v1h-3z"],
                ["#6b4a33", "M17 1h1v1h-1zM18 2h1v1h-1z"],
                ["#5f6a74", "M5 4h1v1h-1zM19 4h2v1h-2zM5 5h1v1h-1zM15 5h2v1h-2zM19 5h2v1h-2zM15 6h3v1h-3zM19 6h1v1h-1zM6 7h1v1h-1zM10 7h1v1h-1zM15 7h5v1h-5zM5 8h1v1h-1zM9 8h2v1h-2zM12 8h2v1h-2zM15 8h2v1h-2zM20 8h1v1h-1zM8 9h1v1h-1zM12 9h2v1h-2zM17 9h1v1h-1zM11 10h4v1h-4zM4 11h1v1h-1zM21 11h1v1h-1zM4 17h1v1h-1zM21 17h1v1h-1zM3 19h1v1h-1zM22 19h1v1h-1zM3 21h1v1h-1zM7 21h1v1h-1zM18 21h1v1h-1zM22 21h1v1h-1zM3 23h1v1h-1zM7 23h1v1h-1zM18 23h1v1h-1zM22 23h1v1h-1zM1 25h1v1h-1zM5 25h1v1h-1zM14 25h1v1h-1zM20 25h1v1h-1zM24 25h1v1h-1z"],
                ["#040607", "M5 10h1v1h-1zM20 10h1v1h-1zM5 11h1v1h-1zM8 11h1v1h-1zM17 11h1v1h-1zM20 11h1v1h-1zM5 12h1v1h-1zM10 12h1v1h-1zM15 12h1v1h-1zM20 12h1v1h-1zM5 13h3v1h-3zM10 13h1v1h-1zM15 13h1v1h-1zM18 13h3v1h-3zM7 14h3v1h-3zM12 14h2v1h-2zM16 14h3v1h-3zM11 15h4v1h-4zM11 16h4v1h-4zM4 18h1v1h-1zM9 18h1v1h-1zM11 18h1v1h-1zM14 18h1v1h-1zM16 18h1v1h-1zM21 18h1v1h-1zM9 19h1v1h-1zM11 19h1v1h-1zM14 19h1v1h-1zM16 19h1v1h-1zM3 20h1v1h-1zM9 20h1v1h-1zM11 20h1v1h-1zM14 20h1v1h-1zM16 20h1v1h-1zM22 20h1v1h-1zM3 22h1v1h-1zM7 22h1v1h-1zM18 22h1v1h-1zM22 22h1v1h-1zM7 24h1v1h-1zM9 24h1v1h-1zM16 24h1v1h-1zM18 24h1v1h-1z"],
                ["#4dff83", "M6 11h2v1h-2zM18 11h2v1h-2zM9 12h1v1h-1zM16 12h1v1h-1z"],
                ["#1cab46", "M6 12h1v1h-1zM19 12h1v1h-1zM8 13h2v1h-2zM16 13h2v1h-2z"],
                ["#e2ffe9", "M7 12h2v1h-2zM17 12h2v1h-2z"]
            ]
        },
        {
            id: "necronwarriorhooded", name: "Necron Warrior (Hooded)", group: "Warhammer 40K", source: "Necrons", viewBox: 26,
            layers: [
                ["#1a1f24", "M7 0h12v1h-12zM6 1h1v1h-1zM19 1h1v1h-1zM6 2h1v1h-1zM19 2h1v1h-1zM4 3h3v1h-3zM19 3h3v1h-3zM3 4h1v1h-1zM6 4h1v1h-1zM19 4h1v1h-1zM22 4h1v1h-1zM3 5h1v1h-1zM6 5h1v1h-1zM19 5h1v1h-1zM22 5h1v1h-1zM2 6h1v1h-1zM7 6h1v1h-1zM18 6h1v1h-1zM23 6h1v1h-1zM2 7h1v1h-1zM8 7h1v1h-1zM17 7h1v1h-1zM23 7h1v1h-1zM2 8h1v1h-1zM23 8h1v1h-1zM2 9h1v1h-1zM23 9h1v1h-1zM2 10h1v1h-1zM23 10h1v1h-1zM2 11h1v1h-1zM23 11h1v1h-1zM2 12h1v1h-1zM23 12h1v1h-1zM1 13h1v1h-1zM24 13h1v1h-1zM1 14h1v1h-1zM24 14h1v1h-1zM1 15h1v1h-1zM24 15h1v1h-1zM1 16h1v1h-1zM24 16h1v1h-1zM1 17h1v1h-1zM24 17h1v1h-1zM1 18h1v1h-1zM24 18h1v1h-1zM1 19h1v1h-1zM24 19h1v1h-1zM0 20h1v1h-1zM25 20h1v1h-1zM0 21h1v1h-1zM25 21h1v1h-1zM0 22h1v1h-1zM7 22h1v1h-1zM18 22h1v1h-1zM25 22h1v1h-1zM0 23h1v1h-1zM7 23h1v1h-1zM18 23h1v1h-1zM25 23h1v1h-1zM0 24h1v1h-1zM7 24h1v1h-1zM18 24h1v1h-1zM25 24h1v1h-1zM0 25h8v1h-8zM11 25h4v1h-4zM18 25h8v1h-8z"],
                ["#c99a3f", "M7 1h1v1h-1zM18 1h1v1h-1zM7 2h1v1h-1zM18 2h1v1h-1zM7 3h1v1h-1zM18 3h1v1h-1zM7 4h1v1h-1zM18 4h1v1h-1zM8 5h1v1h-1zM17 5h1v1h-1zM9 6h2v1h-2zM15 6h2v1h-2zM11 7h1v1h-1zM14 7h1v1h-1zM11 8h1v1h-1zM14 8h1v1h-1zM11 22h1v1h-1zM14 22h1v1h-1zM1 23h6v1h-6zM19 23h6v1h-6zM11 24h1v1h-1zM14 24h1v1h-1z"],
                ["#73808d", "M8 1h2v1h-2zM16 1h2v1h-2zM8 2h2v1h-2zM16 2h2v1h-2zM8 3h2v1h-2zM11 3h1v1h-1zM14 3h1v1h-1zM16 3h2v1h-2zM8 4h1v1h-1zM17 4h1v1h-1zM4 5h2v1h-2zM9 5h1v1h-1zM12 5h2v1h-2zM16 5h1v1h-1zM20 5h2v1h-2zM11 6h1v1h-1zM14 6h1v1h-1zM6 8h1v1h-1zM10 8h1v1h-1zM15 8h1v1h-1zM19 8h1v1h-1zM3 9h3v1h-3zM8 9h1v1h-1zM17 9h1v1h-1zM20 9h3v1h-3zM10 10h1v1h-1zM15 10h1v1h-1zM6 12h1v1h-1zM8 12h1v1h-1zM17 12h1v1h-1zM19 12h1v1h-1zM2 13h4v1h-4zM11 13h1v1h-1zM14 13h1v1h-1zM20 13h4v1h-4zM9 15h1v1h-1zM12 15h2v1h-2zM16 15h1v1h-1zM6 16h1v1h-1zM19 16h1v1h-1zM2 17h4v1h-4zM20 17h4v1h-4zM9 18h1v1h-1zM16 18h1v1h-1zM11 19h1v1h-1zM14 19h1v1h-1zM6 20h1v1h-1zM10 20h1v1h-1zM15 20h1v1h-1zM19 20h1v1h-1zM1 21h5v1h-5zM11 21h1v1h-1zM14 21h1v1h-1zM20 21h5v1h-5zM12 23h2v1h-2z"],
                ["#46515c", "M10 1h1v1h-1zM15 1h1v1h-1zM10 2h1v1h-1zM15 2h1v1h-1zM10 3h1v1h-1zM15 3h1v1h-1zM9 4h3v1h-3zM14 4h3v1h-3zM10 5h2v1h-2zM14 5h2v1h-2zM4 6h3v1h-3zM12 6h2v1h-2zM19 6h3v1h-3zM6 9h1v1h-1zM12 9h2v1h-2zM19 9h1v1h-1zM3 10h3v1h-3zM20 10h3v1h-3zM6 13h1v1h-1zM19 13h1v1h-1zM2 14h4v1h-4zM20 14h4v1h-4zM8 15h1v1h-1zM17 15h1v1h-1zM9 16h1v1h-1zM16 16h1v1h-1zM6 17h1v1h-1zM19 17h1v1h-1zM2 18h4v1h-4zM20 18h4v1h-4zM6 21h1v1h-1zM19 21h1v1h-1zM1 22h5v1h-5zM20 22h5v1h-5zM11 23h1v1h-1zM14 23h1v1h-1z"],
                ["#b4bfc9", "M11 1h1v1h-1zM14 1h1v1h-1zM11 2h1v1h-1zM14 2h1v1h-1zM12 3h2v1h-2zM4 4h2v1h-2zM12 4h2v1h-2zM20 4h2v1h-2zM3 8h3v1h-3zM8 8h2v1h-2zM16 8h2v1h-2zM20 8h3v1h-3zM9 9h3v1h-3zM14 9h3v1h-3zM11 10h1v1h-1zM14 10h1v1h-1zM3 12h3v1h-3zM12 12h2v1h-2zM20 12h3v1h-3zM9 13h1v1h-1zM16 13h1v1h-1zM8 14h1v1h-1zM10 14h1v1h-1zM15 14h1v1h-1zM17 14h1v1h-1zM10 15h2v1h-2zM14 15h2v1h-2zM2 16h4v1h-4zM10 16h6v1h-6zM20 16h4v1h-4zM9 17h1v1h-1zM11 17h1v1h-1zM14 17h1v1h-1zM16 17h1v1h-1zM11 18h1v1h-1zM14 18h1v1h-1zM1 20h5v1h-5zM11 20h4v1h-4zM20 20h5v1h-5zM12 21h2v1h-2z"],
                ["#edf3f6", "M12 1h2v1h-2zM12 2h2v1h-2zM12 10h2v1h-2zM12 11h2v1h-2zM8 13h1v1h-1zM17 13h1v1h-1zM9 14h1v1h-1zM16 14h1v1h-1z"],
                ["#7a5a22", "M7 5h1v1h-1zM18 5h1v1h-1zM8 6h1v1h-1zM17 6h1v1h-1zM9 7h2v1h-2zM15 7h2v1h-2zM1 24h6v1h-6zM19 24h6v1h-6z"],
                ["#2b333b", "M3 6h1v1h-1zM22 6h1v1h-1zM6 10h1v1h-1zM19 10h1v1h-1zM6 14h1v1h-1zM19 14h1v1h-1zM6 18h1v1h-1zM19 18h1v1h-1zM6 22h1v1h-1zM19 22h1v1h-1z"],
                ["#030506", "M3 7h5v1h-5zM18 7h5v1h-5zM7 8h1v1h-1zM18 8h1v1h-1zM7 9h1v1h-1zM18 9h1v1h-1zM7 10h1v1h-1zM18 10h1v1h-1zM3 11h5v1h-5zM11 11h1v1h-1zM14 11h1v1h-1zM18 11h5v1h-5zM7 12h1v1h-1zM9 12h3v1h-3zM14 12h3v1h-3zM18 12h1v1h-1zM7 13h1v1h-1zM10 13h1v1h-1zM12 13h2v1h-2zM15 13h1v1h-1zM18 13h1v1h-1zM7 14h1v1h-1zM11 14h4v1h-4zM18 14h1v1h-1zM2 15h6v1h-6zM18 15h6v1h-6zM7 16h2v1h-2zM17 16h2v1h-2zM7 17h2v1h-2zM10 17h1v1h-1zM12 17h2v1h-2zM15 17h1v1h-1zM17 17h2v1h-2zM7 18h2v1h-2zM10 18h1v1h-1zM12 18h2v1h-2zM15 18h1v1h-1zM17 18h2v1h-2zM2 19h9v1h-9zM12 19h2v1h-2zM15 19h9v1h-9zM7 20h3v1h-3zM16 20h3v1h-3zM7 21h4v1h-4zM15 21h4v1h-4zM8 22h3v1h-3zM15 22h3v1h-3zM8 23h3v1h-3zM15 23h3v1h-3zM9 24h2v1h-2zM15 24h2v1h-2zM10 25h1v1h-1zM15 25h1v1h-1z"],
                ["#1cab46", "M12 7h2v1h-2z"],
                ["#12622c", "M12 8h2v1h-2z"],
                ["#4dff83", "M8 10h2v1h-2zM16 10h2v1h-2zM8 11h1v1h-1zM10 11h1v1h-1zM15 11h1v1h-1zM17 11h1v1h-1z"],
                ["#e2ffe9", "M9 11h1v1h-1zM16 11h1v1h-1z"],
                ["#f2d589", "M12 22h2v1h-2zM12 24h2v1h-2z"]
            ]
        },
        {
            id: "necronoverlord", name: "Necron Overlord", group: "Warhammer 40K", source: "Necrons", viewBox: 26,
            layers: [
                ["#20262c", "M5 0h3v1h-3zM18 0h3v1h-3zM4 1h1v1h-1zM7 1h1v1h-1zM9 1h8v1h-8zM18 1h1v1h-1zM21 1h1v1h-1zM3 2h1v1h-1zM6 2h1v1h-1zM8 2h2v1h-2zM16 2h2v1h-2zM19 2h1v1h-1zM22 2h1v1h-1zM2 3h1v1h-1zM6 3h1v1h-1zM8 3h1v1h-1zM17 3h1v1h-1zM19 3h1v1h-1zM23 3h1v1h-1zM2 4h1v1h-1zM6 4h1v1h-1zM8 4h1v1h-1zM17 4h1v1h-1zM19 4h1v1h-1zM23 4h1v1h-1zM1 5h1v1h-1zM6 5h1v1h-1zM8 5h1v1h-1zM17 5h1v1h-1zM19 5h1v1h-1zM24 5h1v1h-1zM1 6h1v1h-1zM6 6h4v1h-4zM16 6h4v1h-4zM24 6h1v1h-1zM0 7h1v1h-1zM7 7h4v1h-4zM15 7h4v1h-4zM25 7h1v1h-1zM0 8h1v1h-1zM8 8h2v1h-2zM11 8h1v1h-1zM14 8h1v1h-1zM16 8h2v1h-2zM25 8h1v1h-1zM0 9h1v1h-1zM25 9h1v1h-1zM1 10h2v1h-2zM12 10h2v1h-2zM23 10h2v1h-2zM2 11h3v1h-3zM10 11h1v1h-1zM15 11h1v1h-1zM21 11h3v1h-3zM4 12h5v1h-5zM17 12h5v1h-5zM4 13h1v1h-1zM21 13h1v1h-1zM4 14h1v1h-1zM21 14h1v1h-1zM4 15h1v1h-1zM21 15h1v1h-1zM4 16h1v1h-1zM21 16h1v1h-1zM4 17h1v1h-1zM21 17h1v1h-1zM4 18h2v1h-2zM20 18h2v1h-2zM0 19h3v1h-3zM5 19h1v1h-1zM20 19h1v1h-1zM23 19h3v1h-3zM0 20h1v1h-1zM3 20h2v1h-2zM6 20h1v1h-1zM19 20h1v1h-1zM21 20h2v1h-2zM25 20h1v1h-1zM0 21h1v1h-1zM5 21h3v1h-3zM18 21h3v1h-3zM25 21h1v1h-1zM0 22h1v1h-1zM6 22h2v1h-2zM18 22h2v1h-2zM25 22h1v1h-1zM0 23h1v1h-1zM7 23h2v1h-2zM17 23h2v1h-2zM25 23h1v1h-1zM0 24h1v1h-1zM8 24h2v1h-2zM16 24h2v1h-2zM25 24h1v1h-1zM0 25h2v1h-2zM11 25h4v1h-4zM24 25h2v1h-2z"],
                ["#ffe38a", "M5 1h1v1h-1zM4 2h1v1h-1zM10 2h2v1h-2zM3 3h1v1h-1zM9 3h1v1h-1zM3 4h1v1h-1zM9 4h1v1h-1zM2 5h1v1h-1zM2 6h1v1h-1zM1 7h1v1h-1zM1 8h1v1h-1zM12 8h1v1h-1zM1 9h2v1h-2zM10 9h1v1h-1zM3 10h1v1h-1zM10 10h1v1h-1zM5 11h1v1h-1zM1 20h2v1h-2zM3 21h1v1h-1zM4 22h1v1h-1zM5 23h1v1h-1zM7 24h1v1h-1zM9 25h2v1h-2z"],
                ["#dca63a", "M6 1h1v1h-1zM20 1h1v1h-1zM5 2h1v1h-1zM12 2h1v1h-1zM14 2h2v1h-2zM21 2h1v1h-1zM4 3h1v1h-1zM10 3h1v1h-1zM16 3h1v1h-1zM22 3h1v1h-1zM16 4h1v1h-1zM22 4h1v1h-1zM3 5h1v1h-1zM9 5h1v1h-1zM23 5h1v1h-1zM3 6h1v1h-1zM10 6h1v1h-1zM23 6h1v1h-1zM2 7h1v1h-1zM6 7h1v1h-1zM11 7h2v1h-2zM24 7h1v1h-1zM2 8h1v1h-1zM6 8h2v1h-2zM10 8h1v1h-1zM13 8h1v1h-1zM24 8h1v1h-1zM3 9h1v1h-1zM7 9h3v1h-3zM11 9h2v1h-2zM15 9h1v1h-1zM23 9h2v1h-2zM4 10h2v1h-2zM9 10h1v1h-1zM11 10h1v1h-1zM15 10h1v1h-1zM22 10h1v1h-1zM6 11h4v1h-4zM12 11h1v1h-1zM20 11h1v1h-1zM12 12h1v1h-1zM12 13h1v1h-1zM23 20h2v1h-2zM1 21h2v1h-2zM4 21h1v1h-1zM22 21h1v1h-1zM3 22h1v1h-1zM5 22h1v1h-1zM21 22h1v1h-1zM4 23h1v1h-1zM6 23h1v1h-1zM20 23h1v1h-1zM5 24h2v1h-2zM18 24h1v1h-1zM7 25h2v1h-2zM15 25h2v1h-2z"],
                ["#8f6320", "M19 1h1v1h-1zM13 2h1v1h-1zM20 2h1v1h-1zM5 3h1v1h-1zM15 3h1v1h-1zM20 3h2v1h-2zM5 4h1v1h-1zM20 4h1v1h-1zM5 5h1v1h-1zM16 5h1v1h-1zM20 5h1v1h-1zM22 5h1v1h-1zM5 6h1v1h-1zM15 6h1v1h-1zM20 6h1v1h-1zM22 6h1v1h-1zM5 7h1v1h-1zM13 7h2v1h-2zM19 7h2v1h-2zM23 7h1v1h-1zM15 8h1v1h-1zM18 8h2v1h-2zM23 8h1v1h-1zM13 9h2v1h-2zM16 9h3v1h-3zM22 9h1v1h-1zM14 10h1v1h-1zM16 10h1v1h-1zM20 10h2v1h-2zM13 11h1v1h-1zM16 11h4v1h-4zM13 12h1v1h-1zM13 13h1v1h-1zM21 21h1v1h-1zM23 21h2v1h-2zM1 22h2v1h-2zM20 22h1v1h-1zM22 22h3v1h-3zM3 23h1v1h-1zM19 23h1v1h-1zM21 23h2v1h-2zM4 24h1v1h-1zM19 24h3v1h-3zM5 25h2v1h-2zM17 25h4v1h-4z"],
                ["#136a66", "M11 3h4v1h-4zM10 4h1v1h-1zM15 4h1v1h-1zM21 4h1v1h-1zM10 5h1v1h-1zM15 5h1v1h-1zM21 5h1v1h-1zM11 6h4v1h-4zM21 6h1v1h-1zM21 7h2v1h-2zM5 8h1v1h-1zM20 8h3v1h-3zM6 9h1v1h-1zM19 9h3v1h-3zM6 10h2v1h-2zM17 10h3v1h-3z"],
                ["#25aa9c", "M4 4h1v1h-1zM4 5h1v1h-1zM4 6h1v1h-1zM3 7h2v1h-2zM3 8h2v1h-2zM4 9h2v1h-2zM8 10h1v1h-1z"],
                ["#35f06a", "M11 4h1v1h-1zM13 4h2v1h-2zM11 5h3v1h-3zM7 16h1v1h-1zM18 16h1v1h-1zM8 17h2v1h-2zM16 17h2v1h-2z"],
                ["#e4ffe6", "M12 4h1v1h-1zM8 16h1v1h-1zM17 16h1v1h-1z"],
                ["#138a3e", "M14 5h1v1h-1zM7 17h1v1h-1zM18 17h1v1h-1z"],
                ["#eef3f0", "M11 11h1v1h-1zM9 12h1v1h-1zM7 13h1v1h-1z"],
                ["#aeb8b8", "M14 11h1v1h-1zM10 12h2v1h-2zM16 12h1v1h-1zM5 13h2v1h-2zM8 13h4v1h-4zM18 13h1v1h-1zM5 14h1v1h-1zM10 14h3v1h-3zM5 15h1v1h-1zM12 15h1v1h-1zM5 16h1v1h-1zM12 16h1v1h-1zM5 17h1v1h-1zM12 17h1v1h-1zM12 18h1v1h-1zM6 19h1v1h-1zM11 19h1v1h-1zM7 20h1v1h-1zM10 20h1v1h-1zM9 21h3v1h-3zM8 22h1v1h-1zM10 22h1v1h-1zM12 22h1v1h-1zM10 23h1v1h-1zM12 23h1v1h-1zM1 24h1v1h-1zM2 25h1v1h-1z"],
                ["#738084", "M14 12h2v1h-2zM14 13h4v1h-4zM19 13h2v1h-2zM13 14h3v1h-3zM20 14h1v1h-1zM13 15h1v1h-1zM20 15h1v1h-1zM13 16h1v1h-1zM20 16h1v1h-1zM13 17h1v1h-1zM20 17h1v1h-1zM11 18h1v1h-1zM13 18h1v1h-1zM7 19h1v1h-1zM9 19h2v1h-2zM14 19h1v1h-1zM19 19h1v1h-1zM8 20h2v1h-2zM15 20h1v1h-1zM18 20h1v1h-1zM8 21h1v1h-1zM12 21h1v1h-1zM14 21h3v1h-3zM13 22h1v1h-1zM15 22h1v1h-1zM17 22h1v1h-1zM2 23h1v1h-1zM9 23h1v1h-1zM11 23h1v1h-1zM13 23h1v1h-1zM15 23h1v1h-1zM2 24h1v1h-1zM11 24h2v1h-2zM24 24h1v1h-1zM3 25h1v1h-1zM23 25h1v1h-1z"],
                ["#454f55", "M6 14h4v1h-4zM16 14h4v1h-4zM9 15h3v1h-3zM14 15h3v1h-3zM11 16h1v1h-1zM14 16h1v1h-1zM11 17h1v1h-1zM14 17h1v1h-1zM6 18h1v1h-1zM14 18h1v1h-1zM19 18h1v1h-1zM8 19h1v1h-1zM15 19h4v1h-4zM11 20h1v1h-1zM14 20h1v1h-1zM16 20h2v1h-2zM13 21h1v1h-1zM17 21h1v1h-1zM1 23h1v1h-1zM14 23h1v1h-1zM16 23h1v1h-1zM23 23h2v1h-2zM3 24h1v1h-1zM10 24h1v1h-1zM13 24h3v1h-3zM22 24h2v1h-2zM4 25h1v1h-1zM21 25h2v1h-2z"],
                ["#07130d", "M6 15h3v1h-3zM17 15h3v1h-3zM6 16h1v1h-1zM9 16h2v1h-2zM15 16h2v1h-2zM19 16h1v1h-1zM6 17h1v1h-1zM10 17h1v1h-1zM15 17h1v1h-1zM19 17h1v1h-1zM7 18h4v1h-4zM15 18h4v1h-4zM12 19h2v1h-2zM12 20h2v1h-2zM9 22h1v1h-1zM11 22h1v1h-1zM14 22h1v1h-1zM16 22h1v1h-1z"]
            ]
        },
        {
            id: "canoptekscarab", name: "Canoptek Scarab", group: "Warhammer 40K", source: "Necrons", viewBox: 26,
            layers: [
                ["#1c2622", "M8 0h10v1h-10zM5 1h3v1h-3zM12 1h2v1h-2zM18 1h3v1h-3zM3 2h2v1h-2zM12 2h2v1h-2zM21 2h2v1h-2zM2 3h1v1h-1zM12 3h2v1h-2zM23 3h1v1h-1zM1 4h1v1h-1zM12 4h2v1h-2zM24 4h1v1h-1zM1 5h1v1h-1zM9 5h8v1h-8zM24 5h1v1h-1zM0 6h6v1h-6zM8 6h1v1h-1zM17 6h1v1h-1zM20 6h6v1h-6zM0 7h1v1h-1zM6 7h3v1h-3zM11 7h4v1h-4zM17 7h3v1h-3zM25 7h1v1h-1zM0 8h1v1h-1zM7 8h1v1h-1zM10 8h1v1h-1zM15 8h1v1h-1zM18 8h1v1h-1zM25 8h1v1h-1zM0 9h1v1h-1zM6 9h2v1h-2zM9 9h1v1h-1zM16 9h1v1h-1zM18 9h2v1h-2zM25 9h1v1h-1zM0 10h1v1h-1zM6 10h2v1h-2zM9 10h1v1h-1zM16 10h1v1h-1zM18 10h2v1h-2zM25 10h1v1h-1zM1 11h2v1h-2zM6 11h2v1h-2zM9 11h1v1h-1zM16 11h1v1h-1zM18 11h2v1h-2zM23 11h2v1h-2zM2 12h1v1h-1zM4 12h1v1h-1zM6 12h2v1h-2zM10 12h1v1h-1zM15 12h1v1h-1zM18 12h2v1h-2zM21 12h1v1h-1zM23 12h1v1h-1zM1 13h1v1h-1zM5 13h4v1h-4zM11 13h4v1h-4zM17 13h4v1h-4zM24 13h1v1h-1zM0 14h1v1h-1zM3 14h3v1h-3zM7 14h2v1h-2zM17 14h2v1h-2zM20 14h3v1h-3zM25 14h1v1h-1zM2 15h1v1h-1zM4 15h1v1h-1zM7 15h1v1h-1zM10 15h1v1h-1zM15 15h1v1h-1zM18 15h1v1h-1zM21 15h1v1h-1zM23 15h1v1h-1zM2 16h1v1h-1zM6 16h1v1h-1zM9 16h3v1h-3zM14 16h3v1h-3zM19 16h1v1h-1zM23 16h1v1h-1zM2 17h1v1h-1zM6 17h1v1h-1zM9 17h1v1h-1zM12 17h2v1h-2zM16 17h1v1h-1zM19 17h1v1h-1zM23 17h1v1h-1zM9 18h1v1h-1zM16 18h1v1h-1zM7 19h1v1h-1zM10 19h1v1h-1zM15 19h1v1h-1zM18 19h1v1h-1zM8 20h1v1h-1zM11 20h1v1h-1zM14 20h1v1h-1zM17 20h1v1h-1zM9 21h1v1h-1zM16 21h1v1h-1zM10 22h1v1h-1zM15 22h1v1h-1z"],
                ["#45a96f", "M8 1h4v1h-4zM5 2h2v1h-2zM9 2h1v1h-1zM17 2h2v1h-2zM3 3h2v1h-2zM7 3h1v1h-1zM19 3h2v1h-2zM2 4h2v1h-2zM6 4h1v1h-1zM20 4h2v1h-2zM2 5h1v1h-1zM5 5h1v1h-1zM21 5h2v1h-2zM1 7h1v1h-1zM4 7h1v1h-1zM22 7h2v1h-2zM1 8h1v1h-1zM3 8h1v1h-1zM23 8h1v1h-1zM1 9h2v1h-2z"],
                ["#287049", "M14 1h4v1h-4zM10 2h2v1h-2zM14 2h3v1h-3zM19 2h2v1h-2zM8 3h4v1h-4zM14 3h5v1h-5zM21 3h2v1h-2zM7 4h4v1h-4zM15 4h5v1h-5zM22 4h2v1h-2zM6 5h3v1h-3zM17 5h4v1h-4zM23 5h1v1h-1zM6 6h1v1h-1zM19 6h1v1h-1zM5 7h1v1h-1zM20 7h2v1h-2zM24 7h1v1h-1zM4 8h2v1h-2zM20 8h3v1h-3zM24 8h1v1h-1zM3 9h2v1h-2zM21 9h4v1h-4zM1 10h3v1h-3zM22 10h3v1h-3z"],
                ["#a8ebbd", "M7 2h2v1h-2zM5 3h2v1h-2zM4 4h2v1h-2zM3 5h2v1h-2zM2 7h2v1h-2zM2 8h1v1h-1z"],
                ["#184a31", "M11 4h1v1h-1zM14 4h1v1h-1zM7 6h1v1h-1zM18 6h1v1h-1zM6 8h1v1h-1zM19 8h1v1h-1zM5 9h1v1h-1zM20 9h1v1h-1zM4 10h2v1h-2zM20 10h2v1h-2zM3 11h3v1h-3zM20 11h3v1h-3zM5 12h1v1h-1zM20 12h1v1h-1z"],
                ["#d2dcd7", "M9 6h5v1h-5zM9 7h2v1h-2zM8 8h2v1h-2zM8 9h1v1h-1zM8 10h1v1h-1zM8 11h1v1h-1zM3 12h1v1h-1zM8 12h2v1h-2zM2 13h2v1h-2zM9 13h2v1h-2zM1 14h2v1h-2zM6 14h1v1h-1zM9 14h5v1h-5zM0 15h2v1h-2zM5 15h2v1h-2zM8 15h2v1h-2zM11 15h2v1h-2zM0 16h1v1h-1zM4 16h2v1h-2zM7 16h2v1h-2zM12 16h1v1h-1zM0 17h1v1h-1zM4 17h1v1h-1zM7 17h2v1h-2zM0 18h1v1h-1zM4 18h1v1h-1zM7 18h2v1h-2zM4 19h1v1h-1zM8 19h2v1h-2zM9 20h2v1h-2zM10 21h2v1h-2zM11 22h1v1h-1z"],
                ["#87948f", "M14 6h3v1h-3zM15 7h2v1h-2zM16 8h2v1h-2zM17 9h1v1h-1zM17 10h1v1h-1zM17 11h1v1h-1zM16 12h2v1h-2zM22 12h1v1h-1zM4 13h1v1h-1zM15 13h2v1h-2zM22 13h2v1h-2zM14 14h3v1h-3zM19 14h1v1h-1zM23 14h2v1h-2zM13 15h2v1h-2zM16 15h2v1h-2zM19 15h2v1h-2zM24 15h2v1h-2zM1 16h1v1h-1zM13 16h1v1h-1zM17 16h2v1h-2zM20 16h2v1h-2zM25 16h1v1h-1zM1 17h1v1h-1zM5 17h1v1h-1zM17 17h2v1h-2zM21 17h1v1h-1zM25 17h1v1h-1zM1 18h1v1h-1zM5 18h1v1h-1zM17 18h2v1h-2zM21 18h1v1h-1zM25 18h1v1h-1zM1 19h1v1h-1zM5 19h1v1h-1zM16 19h2v1h-2zM21 19h1v1h-1zM1 20h1v1h-1zM5 20h1v1h-1zM15 20h2v1h-2zM1 21h1v1h-1zM5 21h1v1h-1zM14 21h2v1h-2zM6 22h1v1h-1zM14 22h1v1h-1z"],
                ["#06170d", "M11 8h1v1h-1zM14 8h1v1h-1zM10 9h1v1h-1zM15 9h1v1h-1zM10 10h1v1h-1zM15 10h1v1h-1zM10 11h2v1h-2zM14 11h2v1h-2zM11 12h4v1h-4z"],
                ["#3cf56e", "M12 8h2v1h-2zM11 9h1v1h-1zM14 9h1v1h-1zM11 10h1v1h-1zM13 10h2v1h-2zM12 11h2v1h-2zM11 24h4v1h-4z"],
                ["#eaffea", "M12 9h2v1h-2zM12 10h1v1h-1z"],
                ["#4c5955", "M21 13h1v1h-1zM24 16h1v1h-1zM20 17h1v1h-1zM24 17h1v1h-1zM20 18h1v1h-1zM24 18h1v1h-1zM20 19h1v1h-1zM24 19h1v1h-1zM20 20h1v1h-1zM24 20h1v1h-1zM20 21h1v1h-1zM24 21h1v1h-1zM19 22h1v1h-1z"],
                ["#159244", "M10 24h1v1h-1zM15 24h1v1h-1z"]
            ]
        },
        {
            id: "eyeofsauron", name: "Eye of Sauron", group: "Fantasy", source: "The Lord of the Rings", viewBox: 26,
            layers: [
                ["#8c1204", "M10 0h1v1h-1zM15 0h1v1h-1zM12 1h2v1h-2zM7 3h1v1h-1zM19 3h1v1h-1zM7 14h1v1h-1zM19 14h1v1h-1z"],
                ["#ca2c06", "M7 1h1v1h-1zM18 1h1v1h-1zM6 2h1v1h-1zM9 2h1v1h-1zM16 2h1v1h-1zM19 2h1v1h-1zM6 3h1v1h-1zM9 3h1v1h-1zM17 3h1v1h-1zM20 3h1v1h-1zM6 4h1v1h-1zM19 4h1v1h-1zM5 5h1v1h-1zM20 5h1v1h-1zM4 6h1v1h-1zM21 6h1v1h-1zM3 7h1v1h-1zM22 7h1v1h-1zM2 8h1v1h-1zM22 8h1v1h-1zM2 9h1v1h-1zM22 9h1v1h-1zM3 10h1v1h-1zM22 10h1v1h-1zM4 11h1v1h-1zM21 11h1v1h-1zM5 12h1v1h-1zM20 12h1v1h-1zM6 13h1v1h-1zM19 13h1v1h-1zM6 14h1v1h-1zM9 14h1v1h-1zM17 14h1v1h-1zM20 14h1v1h-1zM6 15h1v1h-1zM9 15h1v1h-1zM16 15h1v1h-1zM19 15h1v1h-1zM7 16h1v1h-1zM18 16h1v1h-1z"],
                ["#fc5e08", "M10 1h1v1h-1zM15 1h1v1h-1zM7 2h1v1h-1zM10 2h1v1h-1zM15 2h1v1h-1zM18 2h1v1h-1zM10 3h1v1h-1zM16 3h1v1h-1zM7 4h2v1h-2zM17 4h2v1h-2zM6 5h1v1h-1zM19 5h1v1h-1zM5 6h1v1h-1zM20 6h1v1h-1zM4 7h1v1h-1zM21 7h1v1h-1zM3 8h2v1h-2zM21 8h1v1h-1zM3 9h2v1h-2zM21 9h1v1h-1zM4 10h1v1h-1zM21 10h1v1h-1zM5 11h1v1h-1zM20 11h1v1h-1zM6 12h1v1h-1zM19 12h1v1h-1zM7 13h2v1h-2zM17 13h2v1h-2zM10 14h1v1h-1zM16 14h1v1h-1zM7 15h1v1h-1zM10 15h1v1h-1zM15 15h1v1h-1zM18 15h1v1h-1zM10 16h1v1h-1zM15 16h1v1h-1z"],
                ["#9097ac", "M2 2h1v1h-1zM23 2h1v1h-1z"],
                ["#ffa812", "M11 2h1v1h-1zM14 2h1v1h-1zM11 3h1v1h-1zM15 3h1v1h-1zM9 4h1v1h-1zM16 4h1v1h-1zM7 5h1v1h-1zM10 5h1v1h-1zM15 5h1v1h-1zM18 5h1v1h-1zM6 6h1v1h-1zM9 6h1v1h-1zM16 6h1v1h-1zM19 6h1v1h-1zM5 7h1v1h-1zM8 7h1v1h-1zM17 7h1v1h-1zM20 7h1v1h-1zM5 8h1v1h-1zM8 8h1v1h-1zM17 8h1v1h-1zM20 8h1v1h-1zM5 9h1v1h-1zM8 9h1v1h-1zM17 9h1v1h-1zM20 9h1v1h-1zM5 10h1v1h-1zM8 10h1v1h-1zM17 10h1v1h-1zM20 10h1v1h-1zM6 11h1v1h-1zM9 11h1v1h-1zM16 11h1v1h-1zM19 11h1v1h-1zM7 12h1v1h-1zM10 12h1v1h-1zM15 12h1v1h-1zM18 12h1v1h-1zM9 13h1v1h-1zM16 13h1v1h-1zM11 14h1v1h-1zM15 14h1v1h-1zM11 15h1v1h-1zM14 15h1v1h-1z"],
                ["#585e70", "M2 3h1v1h-1zM23 3h1v1h-1zM1 4h1v1h-1zM24 4h1v1h-1zM1 5h1v1h-1zM24 5h1v1h-1zM1 6h1v1h-1zM24 6h1v1h-1zM1 7h1v1h-1zM24 7h1v1h-1zM3 12h1v1h-1zM22 12h1v1h-1zM3 13h1v1h-1zM22 13h1v1h-1zM4 14h1v1h-1zM21 14h1v1h-1zM4 15h1v1h-1zM21 15h1v1h-1zM4 16h1v1h-1zM21 16h1v1h-1zM5 17h1v1h-1zM20 17h1v1h-1zM5 18h1v1h-1zM20 18h1v1h-1zM4 19h2v1h-2zM19 19h2v1h-2zM4 20h1v1h-1zM21 20h1v1h-1zM3 21h2v1h-2zM22 21h2v1h-2zM3 22h1v1h-1zM22 22h1v1h-1zM2 23h2v1h-2zM23 23h2v1h-2zM2 24h1v1h-1zM23 24h1v1h-1zM2 25h1v1h-1zM23 25h1v1h-1z"],
                ["#74200a", "M3 3h1v1h-1zM22 3h1v1h-1z"],
                ["#ffd83c", "M12 3h3v1h-3zM10 4h1v1h-1zM15 4h1v1h-1zM8 5h1v1h-1zM11 5h1v1h-1zM14 5h1v1h-1zM17 5h1v1h-1zM7 6h1v1h-1zM10 6h1v1h-1zM15 6h1v1h-1zM18 6h1v1h-1zM6 7h1v1h-1zM9 7h1v1h-1zM16 7h1v1h-1zM19 7h1v1h-1zM6 8h1v1h-1zM19 8h1v1h-1zM6 9h1v1h-1zM19 9h1v1h-1zM6 10h1v1h-1zM9 10h1v1h-1zM16 10h1v1h-1zM19 10h1v1h-1zM7 11h1v1h-1zM10 11h1v1h-1zM15 11h1v1h-1zM18 11h1v1h-1zM8 12h1v1h-1zM11 12h1v1h-1zM14 12h1v1h-1zM17 12h1v1h-1zM10 13h1v1h-1zM15 13h1v1h-1zM12 14h3v1h-3z"],
                ["#2c2f3b", "M2 4h1v1h-1zM23 4h1v1h-1zM2 5h1v1h-1zM23 5h1v1h-1zM2 6h1v1h-1zM23 6h1v1h-1zM4 13h1v1h-1zM21 13h1v1h-1zM5 14h1v1h-1zM5 15h1v1h-1zM20 15h1v1h-1zM5 16h2v1h-2zM19 16h2v1h-2zM6 17h1v1h-1zM19 17h1v1h-1zM6 18h1v1h-1zM11 18h1v1h-1zM14 18h1v1h-1zM19 18h1v1h-1zM6 19h2v1h-2zM18 19h1v1h-1zM5 20h1v1h-1zM20 20h1v1h-1zM5 21h1v1h-1zM12 21h2v1h-2zM20 21h2v1h-2zM4 22h1v1h-1zM11 22h4v1h-4zM21 22h1v1h-1zM4 23h1v1h-1zM10 23h2v1h-2zM14 23h2v1h-2zM21 23h2v1h-2zM3 24h1v1h-1zM10 24h2v1h-2zM14 24h2v1h-2zM22 24h1v1h-1zM3 25h1v1h-1zM10 25h2v1h-2zM14 25h2v1h-2zM22 25h1v1h-1z"],
                ["#181a22", "M3 4h1v1h-1zM22 4h1v1h-1zM3 5h1v1h-1zM22 5h1v1h-1zM20 13h1v1h-1zM8 16h1v1h-1zM17 16h1v1h-1zM7 17h3v1h-3zM16 17h3v1h-3zM7 18h3v1h-3zM12 18h2v1h-2zM16 18h3v1h-3zM8 19h2v1h-2zM16 19h2v1h-2zM6 20h3v1h-3zM17 20h3v1h-3zM6 21h3v1h-3zM17 21h3v1h-3zM5 22h3v1h-3zM18 22h3v1h-3zM5 23h3v1h-3zM18 23h3v1h-3zM4 24h3v1h-3zM19 24h3v1h-3zM4 25h3v1h-3zM19 25h3v1h-3z"],
                ["#b03610", "M4 4h1v1h-1zM21 4h1v1h-1zM18 14h1v1h-1z"],
                ["#440602", "M5 4h1v1h-1zM4 5h1v1h-1zM21 5h1v1h-1zM3 6h1v1h-1zM22 6h1v1h-1zM2 7h1v1h-1zM23 7h1v1h-1zM1 8h1v1h-1zM23 8h1v1h-1zM1 9h1v1h-1zM23 9h1v1h-1zM2 10h1v1h-1zM23 10h1v1h-1zM3 11h1v1h-1zM22 11h1v1h-1zM4 12h1v1h-1zM21 12h1v1h-1zM5 13h1v1h-1zM12 16h2v1h-2zM10 17h1v1h-1zM15 17h1v1h-1z"],
                ["#fff698", "M11 4h4v1h-4zM9 5h1v1h-1zM16 5h1v1h-1zM8 6h1v1h-1zM17 6h1v1h-1zM7 7h1v1h-1zM18 7h1v1h-1zM7 8h1v1h-1zM9 8h1v1h-1zM16 8h1v1h-1zM18 8h1v1h-1zM7 9h1v1h-1zM9 9h1v1h-1zM16 9h1v1h-1zM18 9h1v1h-1zM7 10h1v1h-1zM18 10h1v1h-1zM8 11h1v1h-1zM17 11h1v1h-1zM9 12h1v1h-1zM16 12h1v1h-1zM11 13h4v1h-4z"],
                ["#ffffff", "M12 5h2v1h-2zM11 6h1v1h-1zM14 6h1v1h-1zM10 7h2v1h-2zM14 7h2v1h-2zM10 8h2v1h-2zM14 8h2v1h-2zM10 9h2v1h-2zM14 9h2v1h-2zM10 10h2v1h-2zM14 10h2v1h-2zM11 11h1v1h-1zM14 11h1v1h-1zM12 12h2v1h-2z"],
                ["#040102", "M12 6h2v1h-2zM12 7h2v1h-2zM12 8h2v1h-2zM12 9h2v1h-2zM12 10h2v1h-2zM12 11h2v1h-2z"],
                ["#0c0d12", "M10 18h1v1h-1zM15 18h1v1h-1zM10 19h6v1h-6zM9 20h8v1h-8zM9 21h3v1h-3zM14 21h3v1h-3zM8 22h3v1h-3zM15 22h3v1h-3zM8 23h2v1h-2zM12 23h2v1h-2zM16 23h2v1h-2zM7 24h3v1h-3zM12 24h2v1h-2zM16 24h3v1h-3zM7 25h3v1h-3zM12 25h2v1h-2zM16 25h3v1h-3z"]
            ]
        },
        {
            id: "mushroom", name: "Mushroom", group: "Games", source: "MapleStory", viewBox: 26,
            layers: [
                ["#3b1410", "M10 0h6v1h-6zM8 1h2v1h-2zM16 1h2v1h-2zM6 2h2v1h-2zM17 2h2v1h-2zM5 3h1v1h-1zM19 3h1v1h-1zM4 4h1v1h-1zM20 4h1v1h-1zM3 5h1v1h-1zM21 5h1v1h-1zM2 6h1v1h-1zM23 6h1v1h-1zM2 7h1v1h-1zM23 7h1v1h-1zM1 8h1v1h-1zM24 8h1v1h-1zM1 9h1v1h-1zM24 9h1v1h-1zM0 10h1v1h-1zM25 10h1v1h-1zM0 11h1v1h-1zM25 11h1v1h-1zM0 12h1v1h-1zM25 12h1v1h-1zM0 13h1v1h-1zM25 13h1v1h-1zM1 14h1v1h-1zM24 14h1v1h-1zM2 15h2v1h-2zM22 15h2v1h-2zM3 16h1v1h-1zM22 16h1v1h-1zM2 17h1v1h-1zM23 17h1v1h-1zM2 18h1v1h-1zM23 18h1v1h-1zM2 19h1v1h-1zM23 19h1v1h-1zM2 20h1v1h-1zM23 20h1v1h-1zM2 21h1v1h-1zM23 21h1v1h-1zM3 22h1v1h-1zM22 22h1v1h-1zM4 23h2v1h-2zM20 23h2v1h-2zM6 24h14v1h-14z"],
                ["#ffb48c", "M10 1h4v1h-4zM9 2h3v1h-3zM8 3h2v1h-2zM7 4h2v1h-2z"],
                ["#ef4b31", "M14 1h2v1h-2zM12 2h2v1h-2zM16 2h1v1h-1zM12 3h2v1h-2zM17 3h2v1h-2zM12 4h3v1h-3zM17 4h3v1h-3zM4 5h1v1h-1zM11 5h10v1h-10zM3 6h2v1h-2zM10 6h8v1h-8zM20 6h3v1h-3zM3 7h14v1h-14zM20 7h3v1h-3zM2 8h2v1h-2zM7 8h11v1h-11zM20 8h4v1h-4zM2 9h1v1h-1zM8 9h15v1h-15zM1 10h2v1h-2zM8 10h13v1h-13zM1 11h3v1h-3zM7 11h10v1h-10zM19 11h2v1h-2zM2 12h14v1h-14zM20 12h3v1h-3zM3 13h14v1h-14zM19 13h3v1h-3zM8 14h12v1h-12z"],
                ["#ff8a5c", "M8 2h1v1h-1zM6 3h2v1h-2zM10 3h2v1h-2zM5 4h2v1h-2zM9 4h3v1h-3zM5 5h6v1h-6zM5 6h5v1h-5z"],
                ["#fffaf0", "M14 2h2v1h-2zM14 3h3v1h-3zM15 4h2v1h-2zM18 6h2v1h-2zM17 7h3v1h-3zM18 8h2v1h-2zM21 10h2v1h-2zM21 11h2v1h-2z"],
                ["#ff9a86", "M4 8h3v1h-3zM3 9h5v1h-5zM3 10h5v1h-5zM4 11h3v1h-3zM17 11h2v1h-2zM16 12h4v1h-4zM17 13h2v1h-2z"],
                ["#cf3523", "M23 9h1v1h-1zM23 10h2v1h-2zM23 11h2v1h-2zM1 12h1v1h-1zM23 12h2v1h-2zM1 13h2v1h-2zM22 13h3v1h-3zM3 14h5v1h-5zM20 14h3v1h-3z"],
                ["#a8261b", "M2 14h1v1h-1zM23 14h1v1h-1zM4 15h1v1h-1zM21 15h1v1h-1z"],
                ["#7e1d14", "M5 15h16v1h-16z"],
                ["#ffe6c2", "M4 16h1v1h-1zM7 16h14v1h-14zM3 17h1v1h-1zM6 17h1v1h-1zM9 17h8v1h-8zM19 17h2v1h-2zM3 18h1v1h-1zM5 18h2v1h-2zM9 18h8v1h-8zM19 18h1v1h-1zM3 19h4v1h-4zM9 19h8v1h-8zM19 19h1v1h-1zM3 20h8v1h-8zM12 20h1v1h-1zM14 20h1v1h-1zM16 20h4v1h-4zM4 21h8v1h-8zM13 21h1v1h-1zM15 21h4v1h-4zM5 22h12v1h-12z"],
                ["#fff5e2", "M5 16h2v1h-2zM4 17h2v1h-2zM4 18h1v1h-1z"],
                ["#ffcc94", "M21 16h1v1h-1zM21 17h1v1h-1zM20 18h2v1h-2zM20 19h2v1h-2zM20 20h2v1h-2zM3 21h1v1h-1zM19 21h2v1h-2zM4 22h1v1h-1zM17 22h3v1h-3zM6 23h12v1h-12z"],
                ["#1e1414", "M7 17h1v1h-1zM17 17h1v1h-1zM7 18h2v1h-2zM17 18h2v1h-2zM7 19h2v1h-2zM17 19h2v1h-2z"],
                ["#ffffff", "M8 17h1v1h-1zM18 17h1v1h-1z"],
                ["#f2a05a", "M22 17h1v1h-1zM22 18h1v1h-1zM22 19h1v1h-1zM22 20h1v1h-1zM21 21h1v1h-1zM20 22h1v1h-1zM18 23h2v1h-2z"],
                ["#e86a5c", "M11 20h1v1h-1zM13 20h1v1h-1zM15 20h1v1h-1zM12 21h1v1h-1zM14 21h1v1h-1z"],
                ["#d97c3c", "M22 21h1v1h-1zM21 22h1v1h-1z"]
            ]
        },
        {
            id: "sonichu", name: "Sonichu", group: "Games", source: "", viewBox: 26,
            layers: [
                ["#2a1a08", "M0 0h1v1h-1zM3 0h1v1h-1zM22 0h1v1h-1zM25 0h1v1h-1zM0 1h1v1h-1zM4 1h1v1h-1zM21 1h1v1h-1zM25 1h1v1h-1zM1 2h1v1h-1zM5 2h1v1h-1zM20 2h1v1h-1zM24 2h1v1h-1zM1 3h1v1h-1zM6 3h1v1h-1zM12 3h2v1h-2zM19 3h1v1h-1zM24 3h1v1h-1zM2 4h1v1h-1zM7 4h1v1h-1zM10 4h2v1h-2zM14 4h2v1h-2zM18 4h1v1h-1zM23 4h1v1h-1zM2 5h1v1h-1zM8 5h2v1h-2zM16 5h2v1h-2zM23 5h1v1h-1zM3 6h1v1h-1zM22 6h1v1h-1zM4 7h4v1h-4zM18 7h4v1h-4zM3 8h1v1h-1zM8 8h2v1h-2zM16 8h2v1h-2zM22 8h1v1h-1zM3 9h1v1h-1zM10 9h2v1h-2zM14 9h2v1h-2zM22 9h1v1h-1zM2 10h1v1h-1zM12 10h2v1h-2zM23 10h1v1h-1zM2 11h1v1h-1zM23 11h1v1h-1zM1 12h1v1h-1zM24 12h1v1h-1zM0 13h1v1h-1zM25 13h1v1h-1zM1 14h3v1h-3zM22 14h3v1h-3zM2 15h1v1h-1zM23 15h1v1h-1zM2 16h1v1h-1zM23 16h1v1h-1zM1 17h1v1h-1zM18 17h2v1h-2zM24 17h1v1h-1zM0 18h1v1h-1zM15 18h2v1h-2zM18 18h1v1h-1zM25 18h1v1h-1zM1 19h3v1h-3zM11 19h4v1h-4zM18 19h1v1h-1zM22 19h3v1h-3zM4 20h1v1h-1zM10 20h1v1h-1zM16 20h2v1h-2zM21 20h1v1h-1zM5 21h1v1h-1zM11 21h5v1h-5zM20 21h1v1h-1zM6 22h2v1h-2zM18 22h2v1h-2zM8 23h10v1h-10z"],
                ["#6a6078", "M1 0h2v1h-2zM23 0h2v1h-2zM1 1h3v1h-3zM22 1h3v1h-3zM4 2h1v1h-1zM21 2h1v1h-1zM5 3h1v1h-1zM20 3h1v1h-1z"],
                ["#221c26", "M2 2h2v1h-2zM22 2h2v1h-2zM2 3h3v1h-3zM21 3h3v1h-3zM9 11h1v1h-1zM16 11h1v1h-1zM9 12h1v1h-1zM16 12h1v1h-1zM11 13h4v1h-4zM10 14h1v1h-1zM12 14h4v1h-4zM11 15h4v1h-4z"],
                ["#fedb22", "M3 4h3v1h-3zM19 4h3v1h-3zM4 5h3v1h-3zM12 5h2v1h-2zM18 5h4v1h-4zM5 6h3v1h-3zM10 6h6v1h-6zM17 6h4v1h-4zM8 7h10v1h-10zM10 8h6v1h-6zM4 9h1v1h-1zM12 9h2v1h-2zM4 10h1v1h-1zM21 10h1v1h-1zM3 11h2v1h-2zM21 11h1v1h-1zM3 12h2v1h-2zM21 12h2v1h-2zM4 13h2v1h-2zM20 13h2v1h-2zM6 14h1v1h-1zM19 14h1v1h-1zM3 16h2v1h-2zM21 16h1v1h-1zM3 17h2v1h-2zM21 17h2v1h-2zM4 18h1v1h-1zM21 18h1v1h-1zM5 19h1v1h-1zM20 19h1v1h-1zM6 20h1v1h-1zM19 20h1v1h-1zM8 21h1v1h-1zM17 21h1v1h-1z"],
                ["#fff08a", "M6 4h1v1h-1zM12 4h2v1h-2zM7 5h1v1h-1zM10 5h2v1h-2zM14 5h2v1h-2zM8 6h2v1h-2zM16 6h1v1h-1zM4 8h1v1h-1zM3 10h1v1h-1zM2 12h1v1h-1zM3 15h1v1h-1zM2 17h1v1h-1z"],
                ["#d79a12", "M22 4h1v1h-1zM3 5h1v1h-1zM22 5h1v1h-1zM4 6h1v1h-1zM21 6h1v1h-1zM21 8h1v1h-1zM21 9h1v1h-1zM22 10h1v1h-1zM22 11h1v1h-1zM23 12h1v1h-1zM1 13h3v1h-3zM22 13h3v1h-3zM22 15h1v1h-1zM22 16h1v1h-1zM23 17h1v1h-1zM1 18h3v1h-3zM22 18h3v1h-3zM4 19h1v1h-1zM21 19h1v1h-1zM5 20h1v1h-1zM20 20h1v1h-1zM6 21h2v1h-2zM18 21h2v1h-2zM8 22h10v1h-10z"],
                ["#ffffff", "M5 8h3v1h-3zM18 8h3v1h-3zM5 9h5v1h-5zM16 9h5v1h-5zM5 10h4v1h-4zM11 10h1v1h-1zM14 10h2v1h-2zM18 10h3v1h-3zM5 11h3v1h-3zM11 11h4v1h-4zM18 11h3v1h-3zM5 12h3v1h-3zM11 12h4v1h-4zM18 12h3v1h-3zM7 13h1v1h-1zM18 13h1v1h-1zM11 14h1v1h-1zM17 18h1v1h-1zM15 19h3v1h-3zM11 20h5v1h-5z"],
                ["#2fae4a", "M9 10h2v1h-2zM16 10h2v1h-2zM8 11h1v1h-1zM10 11h1v1h-1zM15 11h1v1h-1zM17 11h1v1h-1zM8 12h1v1h-1zM10 12h1v1h-1zM15 12h1v1h-1zM17 12h1v1h-1z"],
                ["#cfd6dc", "M6 13h1v1h-1zM19 13h1v1h-1z"],
                ["#17702c", "M8 13h3v1h-3zM15 13h3v1h-3z"],
                ["#e8262a", "M4 14h2v1h-2zM20 14h2v1h-2zM4 15h2v1h-2zM20 15h2v1h-2z"],
                ["#f0957c", "M7 14h3v1h-3zM16 14h3v1h-3zM6 15h5v1h-5zM15 15h5v1h-5zM5 16h16v1h-16zM5 17h13v1h-13zM20 17h1v1h-1zM6 18h9v1h-9zM19 18h1v1h-1zM7 19h4v1h-4zM9 20h1v1h-1z"],
                ["#c9674f", "M5 18h1v1h-1zM20 18h1v1h-1zM6 19h1v1h-1zM19 19h1v1h-1zM7 20h2v1h-2zM18 20h1v1h-1zM9 21h2v1h-2zM16 21h1v1h-1z"]
            ]
        }
    ]

    function findChar(cid) {
        for (let i = 0; i < characters.length; ++i) {
            if (characters[i].id === cid) return characters[i];
        }
        return characters[0];
    }

    function matchesChar(c) {
        let q = query.trim().toLowerCase();
        if (!q) return true;
        return String(c.name).toLowerCase().indexOf(q) >= 0 ||
               String(c.group).toLowerCase().indexOf(q) >= 0 ||
               String(c.source || "").toLowerCase().indexOf(q) >= 0;
    }

    function searchedChars() {
        let out = [];
        for (let i = 0; i < characters.length; ++i) {
            if (matchesChar(characters[i])) out.push(characters[i]);
        }
        return out;
    }

    function filteredChars() {
        let searched = searchedChars();
        if (filterGroup === "All") return searched;
        let out = [];
        for (let i = 0; i < searched.length; ++i) {
            if (searched[i].group === filterGroup) out.push(searched[i]);
        }
        return out;
    }

    function groupCount(gName) {
        let searched = searchedChars();
        if (gName === "All") return searched.length;
        let n = 0;
        for (let i = 0; i < searched.length; ++i) {
            if (searched[i].group === gName) n += 1;
        }
        return n;
    }

    function visibleSections() {
        let searched = searchedChars();
        let groups = filterGroup === "All" ? groupNames : [filterGroup];
        let out = [];
        for (let gi = 0; gi < groups.length; ++gi) {
            let gName = groups[gi];
            let items = [];
            for (let ci = 0; ci < searched.length; ++ci) {
                if (searched[ci].group === gName) items.push(searched[ci]);
            }
            if (items.length > 0) out.push({ group: gName, items: items });
        }
        return out;
    }

    function paintCharacter(ctx, width, height, charData, tintColor) {
        ctx.clearRect(0, 0, width, height);
        if (!charData) return;
        let vb = charData.viewBox || 20;
        let scale = Math.max(1, Math.floor(Math.min(width, height) / vb));
        let ox = Math.floor((width - vb * scale) / 2);
        let oy = Math.floor((height - vb * scale) / 2);
        ctx.save();
        ctx.translate(ox, oy);
        ctx.scale(scale, scale);

        if (charData.id === "blob") {
            ctx.fillStyle = tintColor;
            ctx.beginPath();
            ctx.arc(8, 8.5, 7, 0, Math.PI * 2);
            ctx.fill();
            ctx.fillStyle = "#171717";
            ctx.fillRect(5.1, 6.5, 1.9, 3.8);
            ctx.fillRect(9.0, 6.5, 1.9, 3.8);
        } else if (charData.layers && charData.layers.length > 0) {
            let re = /M(\d+)\s+(\d+)h(\d+)v(\d+)/g;
            for (let li = 0; li < charData.layers.length; ++li) {
                let layer = charData.layers[li];
                ctx.fillStyle = layer[0];
                let d = layer[1];
                re.lastIndex = 0;
                let m;
                while ((m = re.exec(d)) !== null) {
                    ctx.fillRect(parseInt(m[1], 10), parseInt(m[2], 10), parseInt(m[3], 10), parseInt(m[4], 10));
                }
            }
        }
        ctx.restore();
    }

    readonly property var selectedChar: findChar(value)

    // Current selected companion hero (.companion-current + .companion-preview-large)
    RowLayout {
        width: root.width
        spacing: 14

        Rectangle {
            Layout.preferredWidth: 96
            Layout.preferredHeight: 96
            radius: 10
            color: "#000000"

            Canvas {
                id: heroCanvas
                width: 88
                height: 88
                anchors.centerIn: parent
                property var charObj: root.selectedChar
                property color tint: "#f1ede4"
                onCharObjChanged: requestPaint()
                onTintChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                Component.onCompleted: requestPaint()
                onPaint: root.paintCharacter(getContext("2d"), width, height, charObj, tint)
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: root.selectedChar.name
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                text: root.selectedChar.source ? (root.selectedChar.group + " · " + root.selectedChar.source) : root.selectedChar.group
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }

    // surface.css:45–53: 160px search basis; the chips wrap as a group.
    Flow {
        id: tools
        width: root.width
        spacing: 8

        Rectangle {
            width: tools.width >= 160 + tools.spacing + chips.naturalWidth ? tools.width - tools.spacing - chips.naturalWidth : tools.width
            height: 36.1875
            radius: 8
            color: Theme.surface
            border.width: 1
            border.color: compSearch.activeFocus ? Theme.primary : Theme.border

            TextInput {
                id: compSearch
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                enabled: !root.disabled
                text: root.query
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
                onTextEdited: root.query = text

                Text {
                    visible: compSearch.text === ""
                    text: "Search companions"
                    color: Theme.text_hint
                    font: compSearch.font
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        Flow {
            id: chips
            readonly property real naturalWidth: {
                const items = children.filter(child => child.width > 0);
                return items.reduce((sum, child) => sum + child.width, 0) + Math.max(0, items.length - 1) * spacing;
            }
            width: Math.min(naturalWidth, tools.width)
            spacing: 6

            Repeater {
                model: ["All"].concat(root.groupNames)
                Rectangle {
                    id: chipItem
                    required property string modelData
                    readonly property bool activeChip: root.filterGroup === modelData
                    height: 23.1875
                    width: chipLabel.implicitWidth + 22
                    radius: height / 2
                    color: activeChip ? Theme.v_fill_hi : Theme.v_fill
                    border.width: 1
                    border.color: activeChip ? Theme.accent : "transparent"
                    opacity: root.disabled ? 0.45 : 1.0

                    Text {
                        id: chipLabel
                        anchors.centerIn: parent
                        text: chipItem.modelData + " " + root.groupCount(chipItem.modelData)
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: !root.disabled
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.filterGroup = chipItem.modelData
                    }
                }
            }
        }
    }

    Text {
        visible: root.filteredChars().length === 0
        text: "No companions match"
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 12
    }

    Column {
        width: root.width
        spacing: 6
        visible: root.filteredChars().length > 0

        readonly property bool showHeadings: root.filterGroup === "All" && root.query.trim() === ""
        readonly property var sectionList: root.visibleSections()

        Repeater {
            model: parent.showHeadings ? parent.sectionList : [{ group: "", items: root.filteredChars() }]

            Column {
                id: compSection
                required property var modelData
                required property int index
                width: root.width
                spacing: 6

                Item {
                    visible: compSection.modelData.group !== ""
                    width: compSection.width
                    height: 16.5 + (compSection.index > 0 ? 4 : 0)
                    Text {
                        y: compSection.index > 0 ? 4 : 0
                        text: compSection.modelData.group
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 0.66
                    }
                }

                Item {
                    id: tileGrid
                    width: compSection.width
                    // surface.css:54 — repeat(auto-fill, minmax(92px, 1fr)).
                    readonly property real spacing: 6
                    readonly property int columns: Math.max(1, Math.floor((width + spacing) / (92 + spacing)))
                    readonly property real tileWidth: (width - (columns - 1) * spacing) / columns
                    readonly property real tileHeight: 91.1875 // 56px preview + 6px gap + 13.1875px line + 16px padding and border
                    readonly property int rows: Math.ceil(compSection.modelData.items.length / columns)
                    height: rows * tileHeight + Math.max(0, rows - 1) * spacing

                    Repeater {
                        model: compSection.modelData.items
                        Rectangle {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property bool chosen: root.value === modelData.id
                            x: (index % tileGrid.columns) * (tileGrid.tileWidth + tileGrid.spacing)
                            y: Math.floor(index / tileGrid.columns) * (tileGrid.tileHeight + tileGrid.spacing)
                            width: tileGrid.tileWidth
                            height: tileGrid.tileHeight
                            radius: 10
                            color: chosen ? Theme.v_fill_hi : (tileArea.containsMouse ? Theme.v_hover : Theme.v_fill)
                            border.width: 1
                            border.color: chosen ? Theme.accent : "transparent"
                            opacity: root.disabled ? 0.45 : 1.0

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 12
                                spacing: 6

                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: 56
                                    Layout.preferredHeight: 56
                                    radius: 10
                                    color: "#000000"

                                    Canvas {
                                        width: 52
                                        height: 52
                                        anchors.centerIn: parent
                                        property var charObj: tile.modelData
                                        property color tint: "#f1ede4"
                                        onCharObjChanged: requestPaint()
                                        onTintChanged: requestPaint()
                                        onWidthChanged: requestPaint()
                                        onHeightChanged: requestPaint()
                                        onVisibleChanged: if (visible) requestPaint()
                                        Component.onCompleted: requestPaint()
                                        onPaint: root.paintCharacter(getContext("2d"), width, height, charObj, tint)
                                    }
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: tile.modelData.name
                                    color: tile.chosen ? Theme.text : Theme.text_secondary
                                    font.family: Theme.font_family
                                    font.pixelSize: 11
                                    font.weight: tile.chosen ? Font.Medium : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: tileArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.disabled
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.pickCharacter(tile.modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
