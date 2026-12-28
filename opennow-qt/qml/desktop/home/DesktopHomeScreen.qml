pragma ComponentBehavior: Bound

import QtQuick
import OpenNOW

// Tela inicial no estilo Lunar, usando os dados e o motor do OpenNOW.
FocusScope {
    id: root
    objectName: "desktopHomeScreen"

    readonly property string pageTitle: qsTr("Home")
    readonly property string pageSubtitle: qsTr("Lunar")
    property bool active: true
    property int zone: 0   // 0 = abas, 1 = jogos, 2 = botões
    property int column: 0
    property int selected: 0

    signal routeRequested(string route)
    signal gameRequested(var game)
    signal playRequested(var game)

    anchors.fill: parent
    focus: active
    clip: true
    Accessible.role: Accessible.Pane
    Accessible.name: pageTitle

    readonly property var library: (ShellStore.catalogGames || []).filter(g => !ShellStore.isHidden(g))
    // jogados recentemente primeiro, como no Lunar
    readonly property var games: root.library.slice()
        .sort((a, b) => String(b.lastPlayed || "").localeCompare(String(a.lastPlayed || "")))
        .slice(0, 6)
    readonly property var current: root.games[root.selected] || null
    onGamesChanged: root.selected = Math.max(0, Math.min(root.selected, root.games.length - 1))

    readonly property var tabs: [
        { label: "Jogos", route: "library" },
        { label: "Loja", route: "store" },
        { label: "Amigos", route: "friends" },
        { label: "Configurações", route: "settings" }
    ]
    readonly property var actions: ["Jogar agora", "Detalhes", "Biblioteca"]

    function activate() {
        if (root.zone === 0) root.routeRequested(root.tabs[root.column].route)
        else if (root.zone === 1) { if (root.current) root.gameRequested(root.current) }
        else if (root.column === 2 || !root.current) root.routeRequested("library")
        else if (root.column === 0) root.playRequested(root.current)
        else root.gameRequested(root.current)
    }
    function horizontal(d) {
        if (root.zone === 1)
            root.selected = Math.max(0, Math.min(root.games.length - 1, root.selected + d))
        else
            root.column = Math.max(0, Math.min((root.zone === 0 ? root.tabs : root.actions).length - 1, root.column + d))
    }
    function vertical(d) {
        root.zone = Math.max(0, Math.min(2, root.zone + d))
        root.column = 0
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Left) root.horizontal(-1)
        else if (event.key === Qt.Key_Right) root.horizontal(1)
        else if (event.key === Qt.Key_Up) root.vertical(-1)
        else if (event.key === Qt.Key_Down) root.vertical(1)
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.activate()
        else return
        event.accepted = true
    }

    Rectangle { anchors.fill: parent; color: "#05060a" }
    Image {
        anchors.fill: parent
        source: "qrc:/qt/qml/OpenNOW/res/lunar/wallpaper.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }

    // Palco de 1280x720, escalado para qualquer janela
    Item {
        width: 1280
        height: 720
        anchors.centerIn: parent
        scale: Math.min(root.width / width, root.height / height)

        Row {
            x: 48; y: 24
            spacing: 32
            Repeater {
                model: root.tabs
                Column {
                    id: tab
                    required property int index
                    required property var modelData
                    readonly property bool hot: tabHover.hovered || (root.zone === 0 && root.column === index)
                    spacing: 4
                    Text {
                        text: tab.modelData.label
                        color: tab.index === 0 || tab.hot ? "white" : "#a3a7b5"
                        font.family: Theme.displayFont
                        font.pixelSize: 24
                        font.weight: tab.index === 0 ? Font.Bold : Font.Medium
                    }
                    Rectangle { width: 26; height: 3; color: tab.hot ? "white" : "transparent" }
                    HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.routeRequested(tab.modelData.route) }
                }
            }
        }

        Text {
            id: clock
            property date now: new Date()
            anchors.right: parent.right
            anchors.rightMargin: 48
            y: 28
            text: Qt.formatTime(now, "HH:mm")
            color: "white"
            font.pixelSize: 24
            Timer { interval: 10000; running: root.active; repeat: true; onTriggered: clock.now = new Date() }
        }

        Row {
            x: 48; y: 130
            spacing: 14
            Repeater {
                model: root.games
                Rectangle {
                    id: card
                    required property int index
                    required property var modelData
                    readonly property bool on: root.selected === index
                    width: on ? 184 : 150
                    height: width
                    radius: 20
                    color: "#11131c"
                    border.width: on ? 3 : 1
                    border.color: on ? "white" : "#1fffffff"
                    Behavior on width { NumberAnimation { duration: AppController.reducedMotion ? 0 : 140 } }
                    Accessible.role: Accessible.Button
                    Accessible.name: String(modelData.title || "")

                    RoundedArtwork {
                        anchors.fill: parent
                        anchors.margins: 4
                        artwork: DesktopTokens.artworkUrl(card.modelData, false)
                        fallbackArtwork: DesktopTokens.posterFallbackUrl(card.modelData)
                        fallbackTitle: String(card.modelData.title || "")
                        fallbackColor: "#11131c"
                        cornerRadius: 16
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered) root.selected = card.index
                    }
                    TapHandler { onTapped: root.gameRequested(card.modelData) }
                }
            }
        }

        Column {
            x: 48; y: 440
            spacing: 18
            Text {
                width: 900
                elide: Text.ElideRight
                text: root.current ? String(root.current.title || "")
                    : ShellStore.catalogInitialLoading ? "Carregando seus jogos…" : "Biblioteca vazia"
                color: "white"
                font.family: Theme.displayFont
                font.pixelSize: 46
                font.weight: Font.Black
            }
            Row {
                spacing: 14
                Repeater {
                    model: root.actions
                    Rectangle {
                        id: button
                        required property int index
                        required property string modelData
                        readonly property bool hot: buttonHover.hovered || (root.zone === 2 && root.column === index)
                        width: buttonText.implicitWidth + 56
                        height: 54
                        radius: 27
                        color: index === 0 ? "#0a84ff" : "#cc11131c"
                        border.width: hot ? 3 : 1
                        border.color: hot ? "white" : "#1fffffff"
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData
                        Text {
                            id: buttonText
                            anchors.centerIn: parent
                            text: button.modelData
                            color: "white"
                            font.pixelSize: 18
                            font.weight: Font.Bold
                        }
                        HoverHandler { id: buttonHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                root.zone = 2
                                root.column = button.index
                                root.activate()
                            }
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        root.zone = 1
        if (root.active) Qt.callLater(root.forceActiveFocus)
    }
}
