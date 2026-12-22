"""Check TUPPEN's private queue or create missing resources after approval.

No arguments runs offline. See Documentation/GameCenterSetup.md for live modes.
"""

import argparse
from http.client import HTTPException, HTTPSConnection
import json
import os
from urllib.parse import quote, urlsplit


HOST = "api.appstoreconnect.apple.com"
APP_ID = "6819442657"
BUNDLE = "com.DerFerdi.Tuppen"
QUEUE = BUNDLE + ".PrivateRoom"
SETS = "gameCenterMatchmakingRuleSets"
RULES = "gameCenterMatchmakingRules"
QUEUES = "gameCenterMatchmakingQueues"
SETTINGS = {
    "referenceName": QUEUE + "Rules",
    "ruleLanguageVersion": 1,
    "minPlayers": 2,
    "maxPlayers": 4,
}
CONDITIONS = {
    "SamePartyCode": "partyCode",
    "SameHumanCount": "humanCount",
    "SameProtocolVersion": "protocolVersion",
}


class ConfigurationError(Exception):
    pass


def expression(key):
    return f"requests[0].properties.{key} == requests[1].properties.{key}"


def request(path, token, resource=None):
    # Use one fixed origin. Never follow redirects or print tokens or server bodies.
    connection = HTTPSConnection(HOST, timeout=15)
    try:
        headers = {"Authorization": "Bearer " + token}
        if resource is None:
            connection.request("GET", path, headers=headers)
        else:
            headers["Content-Type"] = "application/json"
            connection.request("POST", path, json.dumps({"data": resource}), headers)
        response = connection.getresponse()
        if response.status != (200 if resource is None else 201):
            raise ConfigurationError(f"App Store Connect returned HTTP {response.status}.")
        return json.load(response)
    finally:
        connection.close()


def collection(get, route, kind, query=""):
    path = "/v1/" + route
    url = path + "?limit=200" + query
    seen_pages = set()
    seen_ids = set()
    rows = []
    while url:
        if url in seen_pages or len(seen_pages) >= 100:
            raise ConfigurationError("Incomplete or repeated pages. Stopping.")
        seen_pages.add(url)
        page = get(url)
        if not isinstance(page["data"], list):
            raise ConfigurationError("Expected a resource collection.")
        for row in page["data"]:
            if row["type"] != kind or not isinstance(row["id"], str) or not row["id"]:
                raise ConfigurationError("Unexpected resource in collection.")
            # Overlapping pages can hide a resource even when the total matches.
            if row["id"] in seen_ids:
                raise ConfigurationError("Repeated resource in collection. Stopping.")
            seen_ids.add(row["id"])
            rows.append(row)
        link = page["links"].get("next")
        paging = page.get("meta", {}).get("paging", {})
        if link is None:
            if paging.get("nextCursor") or paging.get("total", len(rows)) != len(rows):
                raise ConfigurationError("Incomplete collection. Stopping.")
            return rows
        next_url = urlsplit(link)
        if (next_url.scheme != "https" or next_url.netloc != HOST or next_url.path != path
                or not next_url.query or next_url.fragment):
            raise ConfigurationError("Unexpected pagination link.")
        url = path + "?" + next_url.query


def named(rows, name):
    matches = [row for row in rows if row["attributes"]["referenceName"] == name]
    if len(matches) > 1:
        raise ConfigurationError("Duplicate reference name. Inspect the team configuration.")
    return matches[0] if matches else None


def missing_rules(rules):
    missing = dict(CONDITIONS)
    used_names = set()
    for rule in rules:
        attributes = rule["attributes"]
        if attributes["type"] != "COMPATIBLE":
            raise ConfigurationError("Every private-room rule must use COMPATIBLE.")
        # Accept formatting around the operator, never age functions or extra terms.
        operands = [part.strip() for part in attributes["expression"].split("==")]
        name = next((name for name, key in missing.items()
                     if operands == expression(key).split(" == ")), None)
        if not name:
            raise ConfigurationError("Unexpected, relaxed or duplicate compatibility expression.")
        used_names.add(attributes["referenceName"])
        del missing[name]
    if used_names.intersection(missing):
        raise ConfigurationError("A required rule name already refers to another expression.")
    return missing


def rule_set_id(binding):
    # Optional linkage metadata must not mask a shared rule set.
    if (not isinstance(binding, dict) or binding.get("type") != SETS
            or not isinstance(binding.get("id"), str) or not binding["id"]):
        raise ConfigurationError("Invalid matchmaking rule set linkage.")
    return binding["id"]


def plan(get):
    # Queues are team-wide. Check the existing App Store record before proposing writes.
    app = get(f"/v1/apps/{APP_ID}?fields%5Bapps%5D=bundleId")["data"]
    if app["type"] != "apps" or app["id"] != APP_ID or app["attributes"]["bundleId"] != BUNDLE:
        raise ConfigurationError("Unable to confirm the TUPPEN app on this team.")
    rule_set = named(collection(get, SETS, SETS), SETTINGS["referenceName"])
    queues = collection(get, QUEUES, QUEUES, "&include=ruleSet,experimentRuleSet")
    queue = named(queues, QUEUE)
    pending = []
    if rule_set is None:
        if queue:
            raise ConfigurationError("The private queue already exists with another rule set.")
        pending.append({"type": SETS, "attributes": dict(SETTINGS)})
        identifier = None
        missing = CONDITIONS
    else:
        identifier = rule_set["id"]
        attributes = rule_set["attributes"]
        if any(type(attributes[k]) is not type(v) or attributes[k] != v for k, v in SETTINGS.items()):
            raise ConfigurationError("Check the rule set's player range and rule language.")
        for item in queues:
            links = item["relationships"]
            primary = rule_set_id(links["ruleSet"]["data"])
            experiment = links.get("experimentRuleSet", {"data": None})["data"]
            if experiment is not None:
                experiment = rule_set_id(experiment)
            if item is queue:
                if primary != identifier or experiment is not None or item["attributes"].get("classicMatchmakingBundleIds"):
                    raise ConfigurationError("Check the queue's primary, experimental and classic settings.")
            elif identifier in (primary, experiment):
                raise ConfigurationError("The TUPPEN rule set is shared with another queue.")
        base = SETS + "/" + quote(identifier, safe="")
        if collection(get, base + "/relationships/teams", "gameCenterMatchmakingTeams"):
            raise ConfigurationError("The private rule set has unexpected teams.")
        missing = missing_rules(collection(get, base + "/rules", RULES))
        if queue and missing:
            raise ConfigurationError("Active queue has missing rules. Review before changing a live set.")

    for name, field in missing.items():
        pending.append({"type": RULES, "attributes": {
            "type": "COMPATIBLE", "referenceName": name,
            "description": f"Require identical TUPPEN {field} values.",
            "expression": expression(field),
        }})
    if not queue:
        pending.append({"type": QUEUES, "attributes": {"referenceName": QUEUE}})
    return identifier, pending


def apply(get, create):
    identifier, pending = plan(get)
    # Re-read after each creation. Never publish a queue until all rules are visible,
    # and never retry a POST on ambiguous failure or an eventually consistent read.
    while pending:
        resource = pending.pop(0)
        kind = resource["type"]
        if kind != SETS:
            resource["relationships"] = {"ruleSet": {"data": {"type": SETS, "id": identifier}}}
        created = create("/v1/" + kind, resource)["data"]
        if created["type"] != kind or not created["id"]:
            raise ConfigurationError("Unexpected creation response. Inspect before retrying.")
        if kind == SETS:
            identifier = created["id"]
        if plan(get) != (identifier, pending):
            raise ConfigurationError("Unexpected configuration after creation. Inspect before retrying.")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--inspect", action="store_true", help="Verify existing settings using only GET")
    mode.add_argument("--preview", action="store_true", help="List missing resources using only GET")
    mode.add_argument("--apply", choices=[QUEUE], help="Create missing resources on the approved team")
    args = parser.parse_args()
    if not (args.inspect or args.preview or args.apply):
        import unittest
        from pathlib import Path
        suite = unittest.defaultTestLoader.discover(str(Path(__file__).parent), "test_game_center.py")
        if not suite.countTestCases() or not unittest.TextTestRunner().run(suite).wasSuccessful():
            raise ConfigurationError("Offline self-check failed.")
        print("Offline self-check passed. No connection made.")
        return
    token = os.environ.get("ASC_BEARER_TOKEN")
    if not token:
        raise ConfigurationError("Live access requires a short-lived ASC_BEARER_TOKEN.")

    def get(path):
        return request(path, token)

    if args.apply:
        apply(get, lambda path, resource: request(path, token, resource))
    else:
        _, pending = plan(get)
        if pending and args.inspect:
            raise ConfigurationError("Private matchmaking is incomplete. Use --preview to inspect missing resources.")
        if pending:
            for resource in pending:
                print("Would create", resource["type"], json.dumps(resource["attributes"], sort_keys=True))
            return
    print("Verified TUPPEN's private queue, rule set and three strict compatibility expressions.")


if __name__ == "__main__":
    try:
        main()
    except ConfigurationError as error:
        raise SystemExit(str(error)) from None
    except (HTTPException, OSError, ValueError, KeyError, TypeError, AttributeError):
        raise SystemExit("Unable to verify the App Store Connect response. Inspect before retrying.") from None
