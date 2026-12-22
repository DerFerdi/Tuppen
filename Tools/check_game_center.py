"""Read-only check of the TUPPEN private matchmaking queue. See Documentation/GameCenterSetup.md."""

import argparse
from http.client import HTTPException, HTTPSConnection
import json
import os
from urllib.parse import quote


QUEUE = "com.DerFerdi.Tuppen.PrivateRoom"
FIELDS = ("partyCode", "humanCount", "protocolVersion")
SETTINGS = {
    "referenceName": QUEUE + "Rules",
    "ruleLanguageVersion": 1,
    "minPlayers": 2,
    "maxPlayers": 4,
}


class ConfigurationError(Exception):
    pass


def read(path, token):
    # Keep the bearer token on Apple's host. No redirects, server messages or response logging.
    connection = HTTPSConnection("api.appstoreconnect.apple.com", timeout=15)
    try:
        connection.request("GET", "/v1/" + path, headers={"Authorization": "Bearer " + token})
        response = connection.getresponse()
        if response.status != 200:
            raise ConfigurationError(f"App Store Connect returned HTTP {response.status}.")
        page = json.load(response)
        if page.get("links", {}).get("next"):
            raise ConfigurationError("Incomplete results. Inspect all pages manually before release.")
        return page
    finally:
        connection.close()


def rule_set_id(page):
    queues = [q for q in page["data"] if q["attributes"]["referenceName"] == QUEUE]
    if len(queues) != 1:
        raise ConfigurationError("Expected exactly one private TUPPEN queue.")
    queue = queues[0]
    links = queue["relationships"]
    if queue["attributes"].get("classicMatchmakingBundleIds") or links.get("experimentRuleSet", {}).get("data"):
        raise ConfigurationError("Remove classic or experimental matchmaking from the private queue.")
    identifier = links["ruleSet"]["data"]["id"]
    rules = next((r for r in page["included"] if r["id"] == identifier), None)
    if not rules or any(rules["attributes"].get(k) != v for k, v in SETTINGS.items()):
        raise ConfigurationError("Check the associated rule set, player range and rule language.")
    return identifier


def verify_rules(rules):
    expected = {f"requests[0].properties.{key}==requests[1].properties.{key}" for key in FIELDS}
    expressions = set()
    for rule in rules:
        attributes = rule["attributes"]
        if attributes["type"] != "COMPATIBLE":
            raise ConfigurationError("Every private-room rule must use COMPATIBLE.")
        expressions.add("".join(attributes["expression"].split()))
    if len(rules) != len(expected) or expressions != expected:
        raise ConfigurationError("Require strict equality of partyCode, humanCount and protocolVersion.")


def self_test():
    page = {
        "data": [{
            "attributes": {"referenceName": QUEUE},
            "relationships": {"ruleSet": {"data": {"id": "test"}}},
        }],
        "included": [{"id": "test", "attributes": dict(SETTINGS)}],
    }
    rules = [{"attributes": {
        "type": "COMPATIBLE",
        "expression": f"requests[0].properties.{key} == requests[1].properties.{key}",
    }} for key in FIELDS]
    if rule_set_id(page) != "test":
        raise ConfigurationError("Wrong rule set selected.")
    verify_rules(rules)
    page["data"][0]["attributes"]["classicMatchmakingBundleIds"] = ["example"]
    rules[0]["attributes"]["expression"] += " || requests[0].secondsInQueue > `0`"
    for check, value in [(rule_set_id, page), (verify_rules, rules), (verify_rules, rules[1:])]:
        try:
            check(value)
        except ConfigurationError:
            continue
        raise ConfigurationError("The offline check accepted a misconfigured private queue.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inspect", action="store_true", help="Read App Store Connect using ASC_BEARER_TOKEN")
    if not parser.parse_args().inspect:
        self_test()
        print("Offline self-check passed. No connection made.")
        return
    token = os.environ.get("ASC_BEARER_TOKEN")
    if not token:
        raise ConfigurationError("Live inspection requires a short-lived ASC_BEARER_TOKEN.")
    page = read("gameCenterMatchmakingQueues?include=ruleSet,experimentRuleSet&limit=200", token)
    identifier = quote(rule_set_id(page), safe="")
    verify_rules(read(f"gameCenterMatchmakingRuleSets/{identifier}/rules", token)["data"])
    print("Private queue, rule set and compatibility expressions match the documented configuration.")


if __name__ == "__main__":
    try:
        main()
    except ConfigurationError as error:
        raise SystemExit(str(error)) from None
    except (HTTPException, OSError, ValueError, KeyError, TypeError, AttributeError):
        raise SystemExit("Unable to verify the App Store Connect response.") from None
