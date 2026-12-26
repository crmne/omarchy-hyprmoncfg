.pragma library

// The service publishes itself here for bars that give widgets no serviceFor.
// This file sits beside PreviewGuard.qml and ServiceLookup.qml: a library
// imported from another directory would be a separate copy.
var active = null

function publish(service) { active = service }
function current() { return active }
// A retired service must not clear a replacement published during hot reload.
function clear(service) { if (active === service) active = null }

if (typeof module !== "undefined") module.exports = { publish, current, clear }
