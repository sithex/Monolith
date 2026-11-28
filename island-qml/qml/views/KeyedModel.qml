import QtQuick

// A ListModel of {key} rows that follows a list of keys incrementally (the React `key=` contract): rows that
// stay keep their delegate, so a Repeater over it never rebuilds an item the user is holding (a dragged fader)
// when the data behind it is replaced by a fresh array with the same members.
ListModel {
    id: root

    function sync(keys) {
        for (let i = count - 1; i >= 0; --i) {
            if (keys.indexOf(get(i).key) < 0)
                remove(i);
        }
        for (let t = 0; t < keys.length; ++t) {
            let at = -1;
            for (let j = t; j < count; ++j) {
                if (get(j).key === keys[t]) {
                    at = j;
                    break;
                }
            }
            if (at < 0)
                insert(t, { key: keys[t] });
            else if (at !== t)
                move(at, t, 1);
        }
    }
}
