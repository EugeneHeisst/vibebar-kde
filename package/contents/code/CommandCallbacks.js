.pragma library

// A long-lived object with repeatedly added/deleted command-name properties
// crashes QV4 in Qt 6.11.1. Map avoids those object-shape transitions and also
// handles command names such as "constructor" without prototype collisions.
function create() { return new Map(); }

function begin(pending, command, callback) {
    if (pending.has(command)) return false;
    pending.set(command, callback || null);
    return true;
}

function take(pending, command) {
    const callback = pending.get(command);
    pending.delete(command);
    return callback;
}
