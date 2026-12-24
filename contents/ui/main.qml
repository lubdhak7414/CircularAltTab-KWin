import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin

KWin.TabBoxSwitcher {
  id: tabBox

  property var openAnchor: null

  Window {
    id: wnd
    width: pie.implicitWidth
    height: pie.implicitHeight
    visible: false // managed manually for smooth fade
    flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint
    color: "transparent"

    onSceneGraphError: () => {
      // This slot is intentionally left blank, otherwise QtQuick may post a qFatal() message on a graphics reset.
    }

    Pie {
      id: pie
      bg.color: Qt.rgba(Kirigami.Theme.backgroundColor.r,
                        Kirigami.Theme.backgroundColor.g,
                        Kirigami.Theme.backgroundColor.b,
                        pie.bgAlpha)
      opacity: 0.0

      Behavior on opacity {
        NumberAnimation {
          duration: Kirigami.Units.longDuration
          easing.type: Easing.InOutQuad
          // unmap only once fully transparent
          onFinished: if ( pie.opacity===0.0 ) { wnd.visible =false; }
        }
      }

      onImplicitWidthChanged: if ( tabBox.visible ) { requestReposition(); }

      onClicked: {
        // ignore clicks on the center hole / gaps (no piece under cursor)
        // model.activate() is undocumented KWin API - no stability guarantee.
        // For click activation only; keyboard flow uses currentIndex + Alt-release.
        if ( tabBox.model && pie.current>=0 ) { tabBox.model.activate(pie.current); }
      }

      onCloseRequested: (idx)=>{
        // model.close() is undocumented KWin API - no stability guarantee.
        // No documented alternative exists for closing windows from a TabBox switcher.
        if ( tabBox.model && idx>=0 ) { tabBox.model.close(idx); }
      }

      onCurrentChanged: {
        // no hovered piece - hold keyboard selection
        if ( current<0 ) { current =tabBox.currentIndex; }
        // hover writes currentIndex so Alt-release activates the hovered piece
        else if ( tabBox.currentIndex!==current ) { tabBox.currentIndex =current; }
      }

      Item {
        id: centerItem
        anchors.centerIn: parent
        width: pie.inRadius*2
        height: pie.inRadius*2
        z: 10

        readonly property double targetAngle: pie.currentAngle
        readonly property bool hasTarget: !isNaN(targetAngle)
        // hold last angle when cursor leaves (no snap-to-top flicker)
        property double lastAngle: 0
        // hasTarget may not be updated yet here; a NaN would leave the needle blank
        onTargetAngleChanged: if ( !isNaN(targetAngle) ) { lastAngle =targetAngle; }

        Canvas {
          id: needle
          anchors.fill: parent
          visible: centerItem.hasTarget
          rotation: centerItem.lastAngle
          onPaint: {
            let ctx =getContext("2d");
            ctx.reset();
            const cx =width/2.0;
            const tip =8.0;
            const baseY =height*0.30;
            const bw =width*0.08;
            ctx.beginPath();
            ctx.moveTo(cx, tip);
            ctx.lineTo(cx-bw, baseY);
            ctx.lineTo(cx+bw, baseY);
            ctx.closePath();
            ctx.fillStyle =Kirigami.Theme.highlightColor;
            ctx.fill();
          }
          Behavior on rotation {
            RotationAnimation {
              duration: Kirigami.Units.longDuration
              direction: RotationAnimation.Shortest
            }
          }
          onVisibleChanged: requestPaint()
          Component.onCompleted: requestPaint()
        }

        Rectangle {
          id: captionBg
          anchors.centerIn: captionLabel
          width: Math.min(captionLabel.implicitWidth, captionLabel.width) + Kirigami.Units.largeSpacing * 2
          height: captionLabel.implicitHeight + Kirigami.Units.smallSpacing
          radius: Kirigami.Units.cornerRadius
          color: Qt.rgba(Kirigami.Theme.backgroundColor.r,
                         Kirigami.Theme.backgroundColor.g,
                         Kirigami.Theme.backgroundColor.b,
                         0.75)
          visible: captionLabel.text !== ""
        }

        Text {
          id: captionLabel
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.top: parent.top
          // below needle tip when pointing down (tip at ~inRadius*1.92)
          anchors.topMargin: pie.inRadius*1.85
          // wider than center hole so long titles aren't clipped early
          width: pie.inRadius*6
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          maximumLineCount: 3
          elide: Text.ElideRight
          // captions come from the windows themselves: never parse them as markup
          textFormat: Text.PlainText
          font.family: Kirigami.Theme.defaultFont.family
          font.pointSize: Math.round(Kirigami.Theme.defaultFont.pointSize*pie.captionFontScale)
          color: Kirigami.Theme.textColor
          text: pie.currentCaption
        }
      }
    }
  }

  function naturalPieSize() {
    const iR =pie.baseInRadius*pie.sizeFactor;
    const rH =pie.baseRingHeight*pie.sizeFactor;
    const sP =pie.baseRingSpacing*pie.sizeFactor;
    const rC =pie.ringsCount;
    return iR*2+(rH+sP)*rC*2+0.14*((rH+sP)*rC+iR);
  }

  function positionPie() {
    let g =tabBox.screenGeometry;
    const validScreen =g && g.width>0 && g.height>0;
    const naturalSize =naturalPieSize();
    let fit =1.0;

    if ( validScreen ) {
      const margin =0.95;
      fit =Math.min(1.0, g.width*margin/naturalSize, g.height*margin/naturalSize);
    }
    pie.screenFit =fit;
    const size =naturalSize*fit;

    let ax, ay;
    if ( pie.centerOnScreen && validScreen ) {
      ax =g.x+g.width/2;
      ay =g.y+g.height/2;
    } else if ( tabBox.openAnchor ) {
      ax =tabBox.openAnchor.x;
      ay =tabBox.openAnchor.y;
    } else {
      ax =KWin.Workspace.cursorPos.x;
      ay =KWin.Workspace.cursorPos.y;
    }

    wnd.x =ax-size/2;
    wnd.y =ay-size/2;
    if ( validScreen ) {
      wnd.x =Math.max(g.x, Math.min(wnd.x, g.x+g.width-size));
      wnd.y =Math.max(g.y, Math.min(wnd.y, g.y+g.height-size));
    }
  }

  Timer {
    id: repositionTimer
    interval: 0
    onTriggered: tabBox.positionPie();
  }

  function requestReposition() {
    if ( !repositionTimer.running ) { repositionTimer.start(); }
  }

  onVisibleChanged: {
    if ( visible ) {
      releaseTimer.stop();
      pie.model =tabBox.model;
      // reset current BEFORE updateData so bindings re-evaluate after delegates are created
      pie.current =-1;
      pie.screenFit =1.0;
      tabBox.openAnchor =Qt.point(KWin.Workspace.cursorPos.x, KWin.Workspace.cursorPos.y);
      pie.hoverOrigin =tabBox.openAnchor;
      pie.updateData();
      positionPie();
      wnd.visible =true;
      pie.opacity =1.0;
      // restore current after Repeater created delegates, otherwise itemAt(current)==null
      showSelectTimer.restart();
    } else {
      pie.opacity =0.0;
      releaseTimer.restart();
    }
  }

  // drop the slices so their thumbnails stop keeping windows awake. Deferred: this handler runs
  // while the window is still mapped, and emptying the pie there leaves a blank disc fading out
  Timer {
    id: releaseTimer
    interval: 0
    onTriggered: if ( !tabBox.visible ) { pie.model =null; }
  }

  Timer {
    id: showSelectTimer
    interval: 50
    onTriggered: pie.current = tabBox.currentIndex
  }

  onCurrentIndexChanged: {
    pie.current =tabBox.currentIndex;
  }
}
