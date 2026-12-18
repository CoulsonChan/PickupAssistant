"""Create an unsigned workflow source. iOS 27 triggers require a 27+ exporter."""
import argparse
import plistlib
import re
import uuid
from pathlib import Path


TRIGGER = "取"
KEYWORDS = ("取件", "取货", "快递", "驿站", "丰巢", "菜鸟", "开柜", "自提", "包裹", "提货")


def workflow(team, bundle, ios27=True, *, multi=False):
    if multi and not ios27:
        raise ValueError("Embedded message triggers require iOS 27")
    intent = "ImportPickupIntent"
    # Keep the legacy template for systems where the automation is separate.
    source = {"Type": "ExtensionInput"}
    if ios27:
        source = {
            "Type": "TriggerOutput",
            "TriggerIdentifier": "WFMessageTrigger",
            "Aggrandizements": [{"Type": "WFPropertyVariableAggrandizement", "PropertyName": "Content"}],
        }
    message = {
        "WFSerializationType": "WFTextTokenString",
        "Value": {
            "string": "\ufffc",
            "attachmentsByRange": {"{0, 1}": source},
        },
    }
    record = {
        "WFWorkflowName": "取件助手短信自动化" if ios27 else "取件助手自动导入",
        "WFWorkflowClientVersion": "5114.0.8.3" if ios27 else "2600.0.1",
        "WFWorkflowMinimumClientVersion": 1106,
        "WFWorkflowMinimumClientVersionString": "1106",
        "WFWorkflowIcon": {"WFWorkflowIconStartColor": 463140863, "WFWorkflowIconGlyphNumber": 61440},
        "WFWorkflowInputContentItemClasses": ["WFStringContentItem", "WFRichTextContentItem"],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowHasShortcutInputVariables": not ios27,
        "WFWorkflowTypes": ["WFWorkflowTypeShowInSearch"],
        "WFWorkflowImportQuestions": [],
        "WFWorkflowActions": [{
            "WFWorkflowActionIdentifier": f"{bundle}.{intent}",
            "WFWorkflowActionParameters": {
                "AppIntentDescriptor": {
                    "TeamIdentifier": team,
                    "BundleIdentifier": bundle,
                    "Name": "取件助手",
                    "AppIntentIdentifier": intent,
                },
                "message": message,
                "UUID": str(uuid.uuid4()).upper(),
                "ShowWhenRun": False,
            },
        }, {
            # No text needs to leave Shortcuts. The app records the receipt.
            "WFWorkflowActionIdentifier": "is.workflow.actions.nothing",
            "WFWorkflowActionParameters": {"UUID": str(uuid.uuid4()).upper()},
        }],
    }
    if ios27:
        record["WFWorkflowTriggers"] = [{
            "WFTriggerIdentifier": "WFMessageTrigger",
            "WFTriggerUUID": str(uuid.uuid4()).upper(),
            "WFTriggerSerializedParameters": {
                "WFMessageConditions": {
                    "WFSerializationType": "WFContentPredicateTableTemplate",
                    "Value": {
                        "WFActionParameterFilterPrefix": 1,
                        "WFContentPredicateBoundedDate": False,
                        "WFActionParameterFilterTemplates": [
                            {"Property": "Message", "Operator": 1, "Values": {"Text": word}, "Removable": False}
                        ],
                    },
                },
            },
        } for word in (KEYWORDS if multi else (TRIGGER,))]
    return record


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--team", required=True)
    parser.add_argument("--bundle", default="com.zhezhe.pickupassistant")
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--legacy", action="store_true", help="Separate personal automation for iOS 17–26")
    parser.add_argument("--multi", action="store_true", help="One independent message trigger per keyword (iOS 27)")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Z0-9]{10}", args.team):
        parser.error("Expected the 10-character Xcode development team identifier.")
    if args.multi and args.legacy:
        parser.error("Cannot combine --multi with --legacy")
    with args.output.open("xb") as output:
        plistlib.dump(workflow(args.team, args.bundle, not args.legacy, multi=args.multi), output, fmt=plistlib.FMT_BINARY)
