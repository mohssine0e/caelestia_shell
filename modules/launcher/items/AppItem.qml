import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.utils
import qs.modules.launcher.services

Item {
    id: root

    required property DesktopEntry modelData
    required property ScreenState screenState

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: {
            Apps.launch(root.modelData);
            root.screenState.launcher = false;
        }
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        IconImage {
            id: icon

            asynchronous: false
            source: Quickshell.iconPath(root.modelData?.icon, "image-missing")
            implicitSize: parent.height * 0.8

            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            id: textColumn

            readonly property string subtitle: {
                const appName = String(root.modelData?.name ?? "").trim().toLowerCase();
                const commentText = String(root.modelData?.comment ?? "").trim();
                const genericName = String(root.modelData?.genericName ?? "").trim();
                if (commentText && commentText.toLowerCase() !== appName)
                    return commentText;
                return genericName.toLowerCase() !== appName ? genericName : "";
            }

            anchors.left: icon.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.right: favouriteIcon.left
            anchors.rightMargin: Tokens.spacing.medium
            anchors.verticalCenter: icon.verticalCenter

            implicitHeight: name.implicitHeight + (comment.visible ? comment.implicitHeight : 0)

            StyledText {
                id: name

                text: root.modelData?.name ?? ""
                font: Tokens.font.body.medium
                width: parent.width
                elide: Text.ElideRight
            }

            StyledText {
                id: comment

                text: textColumn.subtitle
                visible: text.length > 0
                font: Tokens.font.body.small
                color: Colours.palette.outline

                elide: Text.ElideRight
                width: parent.width

                anchors.top: name.bottom
            }
        }

        Loader {
            id: favouriteIcon

            asynchronous: true
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            active: root.modelData && Strings.testRegexList(GlobalConfig.launcher.favouriteApps, root.modelData.id)

            sourceComponent: MaterialIcon {
                text: "favorite"
                fill: 1
                color: Colours.palette.primary
            }
        }
    }
}
