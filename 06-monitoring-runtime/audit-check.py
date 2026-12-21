#!/usr/bin/env python3
"""Evaluate an audit policy like the API server (first matching rule wins).
Usage: audit-check.py <policy.yaml> <verb> <namespace> <resource> <expected level>"""
import sys, yaml

def matches(rule, verb, ns, res):
    if rule.get("nonResourceURLs"):
        return False
    if rule.get("users") and "alice" not in rule["users"]:
        return False
    if rule.get("userGroups") and "system:authenticated" not in rule["userGroups"]:
        return False
    if rule.get("verbs") and verb not in rule["verbs"]:
        return False
    if rule.get("namespaces") and ns not in rule["namespaces"]:
        return False
    if rule.get("resources"):
        return any(g.get("group", "") == "" and (not g.get("resources") or res in g["resources"])
                   for g in rule["resources"])
    return True

policy, verb, ns, res, want = sys.argv[1:6]
p = yaml.safe_load(open(policy))
level = next((r["level"] for r in p.get("rules", []) if matches(r, verb, ns, res)), "None")
sys.exit(0 if level == want else 1)
