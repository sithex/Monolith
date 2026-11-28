pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../views"

// P11-M: a Repeater over the keyed model keeps a delegate (the held fader) across mixer-changed events that replace
// the whole array; the plain-array Repeater (aab0391 MixerView) rebuilds every delegate on each event.
Item {
    id: host
    width: 200
    height: 100
    property var streams: [{ index: 3 }, { index: 7 }]
    property int created: 0

    component KeyedItem: Item {
        required property int key
        Component.onCompleted: host.created++
    }
    KeyedModel { id: keyed }
    Repeater {
        id: keyedRep
        model: keyed
        delegate: KeyedItem {}
    }
    Repeater {
        id: arrayRep
        model: host.streams
        delegate: Item { required property var modelData }
    }

    TestCase {
        name: "KeyedStreams"
        when: windowShown
        function test_identity_survives_event_replacement() {
            keyed.sync(host.streams.map(s => s.index));
            compare(keyedRep.count, 2);
            const held = keyedRep.itemAt(0);
            const heldArr = arrayRep.itemAt(0);
            for (let i = 0; i < 3; ++i) {
                host.streams = [{ index: 3, volumePercent: 40 + i }, { index: 7, volumePercent: 10 }];   // same members, new levels
                keyed.sync(host.streams.map(s => s.index));
            }
            verify(keyedRep.itemAt(0) === held, "keyed delegate must survive 3 events");
            compare(host.created, 2);
            verify(arrayRep.itemAt(0) !== heldArr, "control: the array model rebuilds (the aab0391 behaviour)");
            host.streams = [{ index: 7 }, { index: 9 }];
            keyed.sync(host.streams.map(s => s.index));
            compare(keyedRep.count, 2);
            compare((keyedRep.itemAt(0) as KeyedItem).key, 7);
            compare((keyedRep.itemAt(1) as KeyedItem).key, 9);
            compare(host.created, 3);
        }
    }
}
