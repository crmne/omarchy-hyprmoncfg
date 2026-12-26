import QtQuick
import QtTest
import "../.."
import "../../Bridge.js" as Bridge

// The panel finds its preview guard under Omarchy's bar and under one that
// gives widgets no serviceFor (Omarchy's pluginShellForBarEntry).
Item {
  id: stage

  QtObject { id: guard }
  QtObject { id: replacement }
  QtObject {
    id: omarchyShell
    function serviceFor(id) { return id === "crmne.hyprmoncfg" ? guard : null }
  }
  QtObject {
    id: replacementShell
    function serviceFor(id) { return null }
  }
  Component {
    id: lookupComponent
    ServiceLookup { moduleName: "crmne.hyprmoncfg" }
  }

  TestCase {
    name: "ServiceLookup"

    function cleanup() { Bridge.clear(Bridge.current()) }

    function test_omarchys_bar_hands_out_the_guard() {
      Bridge.publish(replacement)
      var lookup = createTemporaryObject(lookupComponent, stage, { shell: omarchyShell })
      compare(lookup.service, guard)
      wait(1100)
      compare(lookup.service, guard)
      compare(lookup.published, null)
    }

    function test_a_replacement_bar_finds_the_published_guard() {
      Bridge.publish(guard)
      var lookup = createTemporaryObject(lookupComponent, stage, { shell: replacementShell })
      tryCompare(lookup, "service", guard, 500)
    }

    function test_a_guard_published_later_or_reloaded_is_picked_up() {
      var lookup = createTemporaryObject(lookupComponent, stage, { shell: replacementShell })
      wait(50)
      compare(lookup.service, null)
      Bridge.publish(guard)
      tryCompare(lookup, "service", guard, 2000)
      Bridge.publish(replacement)
      Bridge.clear(guard)
      tryCompare(lookup, "service", replacement, 2000)
    }

    function test_a_guard_does_not_appear_in_the_middle_of_a_preview() {
      var lookup = createTemporaryObject(lookupComponent, stage, { shell: replacementShell, held: true })
      Bridge.publish(guard)
      wait(1100)
      compare(lookup.service, null)
      lookup.held = false
      tryCompare(lookup, "service", guard, 500)
      // Once found it stays through a preview.
      lookup.held = true
      wait(1100)
      compare(lookup.service, guard)
    }

    function test_no_shell_and_no_guard_is_no_service() {
      var lookup = createTemporaryObject(lookupComponent, stage)
      wait(50)
      compare(lookup.service, null)
    }
  }
}
