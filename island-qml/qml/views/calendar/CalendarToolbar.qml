pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views
import "../settings"

// Top toolbar: Prev/Month label/Next + Month / Agenda buttons
RowLayout {
    id: toolbar
    required property Views.CalendarView view

    Layout.fillWidth: true
    spacing: 8

    SettingsButton {
        text: "‹"
        variant: "secondary"
        onClicked: {
            let m = toolbar.view.displayMonth;
            toolbar.view.displayMonth = new Date(m.getFullYear(), m.getMonth() - 1, 1);
        }
    }

    Text {
        text: toolbar.view.monthLabel()
        color: Theme.text
        font.family: Theme.font_family
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }

    SettingsButton {
        text: "›"
        variant: "secondary"
        onClicked: {
            let m = toolbar.view.displayMonth;
            toolbar.view.displayMonth = new Date(m.getFullYear(), m.getMonth() + 1, 1);
        }
    }

    Item { Layout.fillWidth: true }

    SettingsButton {
        text: "Month"
        variant: "secondary"
        pressedHighlight: toolbar.view.viewMode === "month"
        onClicked: toolbar.view.viewMode = "month"
    }

    SettingsButton {
        text: "Agenda"
        variant: "secondary"
        pressedHighlight: toolbar.view.viewMode === "agenda"
        onClicked: toolbar.view.viewMode = "agenda"
    }
}
