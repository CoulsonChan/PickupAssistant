from pathlib import Path
import plistlib
import unittest

from make_shortcut import KEYWORDS, workflow
from package_automation import validate


class AutomationTest(unittest.TestCase):
    def setUp(self):
        self.ref = plistlib.loads(Path(__file__).with_name("取件助手短信自动化.plist").read_bytes())
        app = self.ref["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["AppIntentDescriptor"]
        self.example = workflow(app["TeamIdentifier"], app["BundleIdentifier"])
        self.multi = workflow(app["TeamIdentifier"], app["BundleIdentifier"], multi=True)

    def test_independent_message_triggers(self):
        words = []
        for trigger in self.multi["WFWorkflowTriggers"]:
            self.assertEqual(trigger["WFTriggerIdentifier"], "WFMessageTrigger")
            condition, = trigger["WFTriggerSerializedParameters"]["WFMessageConditions"]["Value"]["WFActionParameterFilterTemplates"]
            self.assertEqual((condition["Property"], condition["Operator"]), ("Message", 1))
            words.append(condition["Values"]["Text"])
        self.assertEqual(tuple(words), KEYWORDS)
        self.assertEqual(len(set(words)), 10)
        self.assertEqual(self.multi["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["message"],
                         self.ref["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["message"])
        reordered = dict(self.multi, WFWorkflowTriggers=self.multi["WFWorkflowTriggers"][::-1])
        validate(reordered, self.multi)

    def test_no_missing_or_reused_triggers(self):
        rules = self.multi["WFWorkflowTriggers"]
        for invalid in [self.example["WFWorkflowTriggers"], rules[:-1], rules[:-1] + [rules[0]],
                        rules[:-1] + [dict(rules[0], WFTriggerUUID=rules[-1]["WFTriggerUUID"])]]:
            with self.assertRaises(ValueError):
                validate(dict(self.multi, WFWorkflowTriggers=invalid), self.multi)

    def test_combined_conditions_rejected(self):
        import copy
        combined = copy.deepcopy(self.multi)
        rules = combined["WFWorkflowTriggers"]
        def conditions(trigger):
            return trigger["WFTriggerSerializedParameters"]["WFMessageConditions"]["Value"]["WFActionParameterFilterTemplates"]
        conditions(rules[0]).extend(conditions(rules.pop()))
        with self.assertRaises(ValueError):
            validate(combined, self.multi)

    def test_native_trigger_and_body(self):
        validate(self.example, self.ref)
        trigger, = self.example["WFWorkflowTriggers"]
        self.assertEqual(trigger["WFTriggerIdentifier"], "WFMessageTrigger")
        condition, = trigger["WFTriggerSerializedParameters"]["WFMessageConditions"]["Value"]["WFActionParameterFilterTemplates"]
        self.assertEqual(condition["Values"], {"Text": "取"})
        self.assertEqual(condition["Property"], "Message")
        first, end = self.example["WFWorkflowActions"]
        source = first["WFWorkflowActionParameters"]["message"]["Value"]["attachmentsByRange"]["{0, 1}"]
        self.assertEqual(source["Type"], "TriggerOutput")
        self.assertEqual(source["Aggrandizements"][0]["PropertyName"], "Content")
        self.assertEqual(end["WFWorkflowActionIdentifier"], "is.workflow.actions.nothing")

    def test_lost_trigger(self):
        del self.example["WFWorkflowTriggers"]
        with self.assertRaises(ValueError):
            validate(self.example, self.ref)

    def test_wrong_message_source(self):
        self.example["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["message"] = "取件码"
        with self.assertRaises(ValueError):
            validate(self.example, self.ref)

    def test_unrelated_action(self):
        self.example["WFWorkflowActions"].append({"WFWorkflowActionIdentifier": "is.workflow.actions.showresult"})
        with self.assertRaises(ValueError):
            validate(self.example, self.ref)

    def test_rule_change(self):
        trigger, = self.example["WFWorkflowTriggers"]
        trigger["WFTriggerSerializedParameters"] = {}
        with self.assertRaises(ValueError):
            validate(self.example, self.ref)


if __name__ == "__main__":
    unittest.main()
