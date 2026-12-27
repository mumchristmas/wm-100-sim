import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

// Two sections of the same permanent table. The coloured edges are the
// contact plane, not additional rails added to the assembly.
ColumnLayout {
    id:choice
    required property string mount
    required property string prefix
    signal chosen(string value)
    signal tablePicked()
    property bool highlighted:false
    spacing:5
    Rectangle {
        Layout.fillWidth:true
        implicitHeight:36
        radius:6
        color:choice.highlighted?"#baecda":"#ebf1f5"
        border.color:"#d7e3e8"
        Rectangle{x:0;width:5;height:parent.height;radius:3;color:"#577186"}
        Text{
            x:12;anchors.verticalCenter:parent.verticalCenter
            width:parent.width-machines.width-21;elide:Text.ElideRight
            font.pixelSize:12;font.weight:Font.DemiBold;color:"#244258"
            text:width<92?"C 转盘":"C 转盘与球规"
        }
        MouseArea{
            objectName:choice.prefix+"Table"
            anchors{left:parent.left;top:parent.top;bottom:parent.bottom;right:machines.left}
            cursorShape:Qt.PointingHandCursor
            onClicked:choice.tablePicked()
        }
        Row{
            id:machines
            anchors{right:parent.right;rightMargin:4;verticalCenter:parent.verticalCenter}
            spacing:2
            Repeater {
                model:["WM-100","XM-100"]
                delegate:Basic.AbstractButton{
                    id:machine
                    required property int index
                    required property string modelData
                    readonly property bool selected:index===0?!choice.mount:!!choice.mount
                    objectName:choice.prefix+(index===0?"Wm":"Xm")
                    width:72;height:28;text:modelData
                    Accessible.name:text
                    Accessible.checkable:true;Accessible.checked:selected
                    hoverEnabled:true
                    background:Rectangle{
                        radius:5
                        color:machine.selected?"#00796b":machine.hovered?"#fcffff":"transparent"
                    }
                    contentItem:Text{
                        text:machine.text;color:machine.selected?"white":"#36556b"
                        font.pixelSize:12;font.weight:Font.DemiBold
                        horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                    }
                    onClicked:if(!selected)choice.chosen(index===0?"":"xm-rails")
                }
            }
        }
    }
    RowLayout {
        visible:!!choice.mount
        Layout.fillWidth:true
        spacing:6
        Repeater {
            model:["xm-rails","xm-disc"]
            delegate:Basic.AbstractButton {
                id:option
                required property int index
                required property string modelData
                readonly property bool rails:modelData==="xm-rails"
                readonly property bool selected:choice.mount===modelData
                objectName:choice.prefix+(rails?"Rails":"Disc")
                text:rails?"硬轨面":"圆盘面  −15 mm"
                Accessible.name:text
                Accessible.checkable:true
                Accessible.checked:selected
                hoverEnabled:true
                Layout.fillWidth:true
                Layout.minimumWidth:0
                Layout.preferredWidth:rails?103:145
                implicitHeight:44
                background:Rectangle{
                    color:option.selected?"#dff4ed":option.hovered?"#eef8f6":"white"
                    radius:8;border.color:option.selected?"#288b7e":"#d7e3e8"
                }
                contentItem:Row{
                    spacing:5
                    leftPadding:Math.max(2,(width-(profile.visible?profile.width+spacing:0)-label.width)/2)
                    Item{
                        id:profile
                        visible:option.width>=label.width+48
                        width:32;height:20;anchors.verticalCenter:parent.verticalCenter
                        Rectangle{x:0;y:11;width:32;height:7;radius:2;color:"#93a9b6"}
                        Repeater{
                            model:2
                            delegate:Item{
                                required property int index
                                x:index===0?7:19;y:4;width:6;height:8
                                Rectangle{anchors.fill:parent;radius:1;color:"#587386"}
                                Rectangle{x:option.rails?-1:index===0?-7:6;y:option.rails?-1:6
                                    width:option.rails?8:7;height:3;radius:1;color:"#007968"}
                            }
                        }
                    }
                    Text{
                        id:label;text:option.text;anchors.verticalCenter:parent.verticalCenter
                        color:option.selected?"#016c60":"#244258"
                        font.pixelSize:12;font.weight:option.selected?Font.DemiBold:Font.Medium
                    }
                }
                onClicked:choice.chosen(modelData)
            }
        }
    }
}
