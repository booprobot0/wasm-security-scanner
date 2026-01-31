"""
Safe Python skill example for wasm-security-scanner
"""

import skill_component.exports

class Skill(skill_component.exports.Skill):
    def run(self) -> str:
        return "✅ Safe Python skill executed in WASM sandbox!"