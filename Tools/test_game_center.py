"""Offline regression tests for the private matchmaking setup operation."""

from copy import deepcopy
import unittest

import check_game_center as gc


class Account:
    """Small in-memory App Store Connect collection with no network or credentials."""

    def __init__(self):
        self.creations = []
        self.rows = {
            gc.SETS: [], gc.QUEUES: [],
            gc.SETS + "/1/relationships/teams": [],
            gc.SETS + "/1/rules": [],
        }

    @property
    def rules(self):
        return self.rows[gc.SETS + "/1/rules"]

    def get(self, url):
        path = url.split("?")[0].removeprefix("/v1/")
        if path == "apps/" + gc.APP_ID:
            return {"data": {"type": "apps", "id": gc.APP_ID, "attributes": {"bundleId": gc.BUNDLE}}}
        return {"data": deepcopy(self.rows[path]), "links": {"self": url}}

    def create(self, path, resource):
        kind = resource["type"]
        if path != "/v1/" + kind:
            raise AssertionError("Wrong endpoint")
        self.creations.append(deepcopy(resource))
        entry = dict(resource, id=str(len(self.creations)))
        self.rows[gc.SETS + "/1/rules" if kind == gc.RULES else kind].append(entry)
        return {"data": deepcopy(entry)}


class GameCenterSetupTests(unittest.TestCase):
    def setUp(self):
        self.account = Account()

    def create_all(self):
        gc.apply(self.account.get, self.account.create)

    def test_preview_creation_order_and_repeat(self):
        _, preview = gc.plan(self.account.get)
        self.assertEqual(self.account.creations, [])
        self.assertEqual([row["type"] for row in preview], [gc.SETS] + [gc.RULES] * 3 + [gc.QUEUES])
        self.create_all()
        self.assertEqual(self.account.creations[0], {"type": gc.SETS, "attributes": {
            "referenceName": "com.DerFerdi.Tuppen.PrivateRoomRules",
            "ruleLanguageVersion": 1, "minPlayers": 2, "maxPlayers": 4,
        }})
        for row in self.account.creations[1:]:
            self.assertEqual(row["relationships"], {"ruleSet": {"data": {"type": gc.SETS, "id": "1"}}})
        self.assertEqual(self.account.creations[-1]["attributes"], {"referenceName": "com.DerFerdi.Tuppen.PrivateRoom"})
        self.assertEqual({rule["attributes"]["expression"] for rule in self.account.rules}, {
            "requests[0].properties.partyCode == requests[1].properties.partyCode",
            "requests[0].properties.humanCount == requests[1].properties.humanCount",
            "requests[0].properties.protocolVersion == requests[1].properties.protocolVersion",
        })
        self.assertEqual(gc.plan(self.account.get), ("1", []))
        self.create_all()
        self.assertEqual(len(self.account.creations), 5)

    def test_resume_only_missing_inactive_rules_after_interruption(self):
        def interrupted(path, resource):
            result = self.account.create(path, resource)
            if len(self.account.creations) == 2:
                raise TimeoutError
            return result
        with self.assertRaises(TimeoutError):
            gc.apply(self.account.get, interrupted)
        self.assertFalse(self.account.rows[gc.QUEUES])
        self.create_all()
        self.assertEqual(len(self.account.creations), 5)

    def test_incomplete_read_after_creation_does_not_repeat_write(self):
        def stale_get(url):
            result = self.account.get(url)
            if url.startswith("/v1/" + gc.SETS + "?"):
                result["data"] = []
            return result
        with self.assertRaises(gc.ConfigurationError):
            gc.apply(stale_get, self.account.create)
        self.assertEqual(len(self.account.creations), 1)

    def test_incorrect_app_identity_stops_before_writing(self):
        def incorrect_app(url):
            return {"data": {"type": "apps", "id": gc.APP_ID, "attributes": {"bundleId": "other"}}}

        with self.assertRaises(gc.ConfigurationError):
            gc.apply(incorrect_app, self.account.create)
        self.assertEqual(self.account.creations, [])

    def test_divergent_live_resources_are_never_modified(self):
        self.create_all()
        original = deepcopy(self.account)
        for scenario in ("classic", "experimental", "wrong set", "shared", "duplicate queue", "wrong limit",
                         "wrong language", "missing", "duplicate", "relaxed", "wrong type", "teams"):
            with self.subTest(scenario=scenario):
                self.account = deepcopy(original)
                queues = self.account.rows[gc.QUEUES]
                links = queues[0]["relationships"]
                settings = self.account.rows[gc.SETS][0]["attributes"]
                rules = self.account.rules
                if scenario == "classic":
                    queues[0]["attributes"]["classicMatchmakingBundleIds"] = ["other"]
                elif scenario == "experimental":
                    links["experimentRuleSet"] = {"data": {"type": gc.SETS, "id": "extra"}}
                elif scenario == "wrong set":
                    links["ruleSet"]["data"]["id"] = "other"
                elif scenario == "shared":
                    queues.append(dict(queues[0], id="other", attributes={"referenceName": "unrelated"}))
                elif scenario == "duplicate queue":
                    queues.append(dict(queues[0], id="other"))
                elif scenario == "wrong limit":
                    settings["maxPlayers"] = 6
                elif scenario == "wrong language":
                    settings["ruleLanguageVersion"] = True
                elif scenario == "missing":
                    rules.pop()
                elif scenario == "duplicate":
                    rules.append(rules[0])
                elif scenario == "relaxed":
                    rules[0]["attributes"]["expression"] += " || requests[0].secondsInQueue > `0`"
                elif scenario == "wrong type":
                    rules[0]["attributes"]["type"] = "MATCH"
                elif scenario == "teams":
                    self.account.rows[gc.SETS + "/1/relationships/teams"].append(
                        {"type": "gameCenterMatchmakingTeams", "id": "example"}
                    )
                with self.assertRaises(gc.ConfigurationError):
                    self.create_all()
                self.assertEqual(len(self.account.creations), 5)

    def test_metadata_cannot_hide_a_shared_rule_set_during_resume(self):
        self.create_all()
        queue = self.account.rows[gc.QUEUES][0]
        links = queue["relationships"]
        links["ruleSet"]["data"]["meta"] = {"example": True}
        self.assertEqual(gc.plan(self.account.get), ("1", []))

        # A partial set may only be completed when no other queue is using it.
        queue["attributes"]["referenceName"] = "unrelated"
        self.account.rules.pop()
        with self.assertRaises(gc.ConfigurationError):
            self.create_all()
        links["experimentRuleSet"] = links["ruleSet"]
        links["ruleSet"] = {"data": {"type": gc.SETS, "id": "other"}}
        with self.assertRaises(gc.ConfigurationError):
            self.create_all()
        links["experimentRuleSet"]["data"]["id"] = 1
        with self.assertRaises(gc.ConfigurationError):
            self.create_all()
        self.assertEqual(len(self.account.creations), 5)

    def test_overlapping_pages_cannot_hide_a_queue_even_when_the_total_matches(self):
        path = "/v1/" + gc.QUEUES
        row = {"type": gc.QUEUES, "id": "1", "attributes": {"referenceName": "unrelated"},
               "relationships": {"ruleSet": {"data": {"type": gc.SETS, "id": "other"}}}}

        def overlapping(url):
            if not url.startswith(path + "?"):
                return self.account.get(url)
            links = {"self": url}
            if "cursor=2" not in url:
                links["next"] = "https://" + gc.HOST + path + "?cursor=2"
            return {"data": [row], "links": links, "meta": {"paging": {"limit": 1, "total": 2}}}

        with self.assertRaises(gc.ConfigurationError):
            gc.apply(overlapping, self.account.create)
        self.assertEqual(self.account.creations, [])

    def test_pagination_refuses_external_or_incomplete_pages(self):
        path = "/v1/" + gc.SETS
        base = "https://" + gc.HOST + path
        row = {"type": gc.SETS, "id": "1"}

        def pages(url):
            if "cursor=2" in url:
                return {"data": [row], "links": {"self": url}}
            return {"data": [], "links": {"self": url, "next": base + "?cursor=2"}}
        self.assertEqual(gc.collection(pages, gc.SETS, gc.SETS), [row])
        for link in ("https://example.org" + path + "?cursor=2", base + "/other?cursor=2", base + "?limit=200"):
            with self.assertRaises(gc.ConfigurationError):
                gc.collection(lambda url: {"data": [], "links": {"next": link}}, gc.SETS, gc.SETS)
        with self.assertRaises(gc.ConfigurationError):
            gc.collection(lambda url: {"data": [], "links": {}, "meta": {"paging": {"total": 2}}}, gc.SETS, gc.SETS)
