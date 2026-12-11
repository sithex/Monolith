import QtQuick

Item {
    property int columns: 80
    property int lines: 25
    property int scrollbarMaximum: 0
    property int scrollbarCurrentValue: 0
    signal changedContentSizeSignal()
    signal ptyInput(string data)
    signal linkActivated(string uri)
    function setLook(family, size, scrollback, cursorStyle, cursorBlink) {}
    function setTheme(ink, base, cursor, ansi) {}
    function setScroll(position) {}
    function resetTerminal() {}
    function writeOutput(data) {}
}
