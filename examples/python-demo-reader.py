"""
Python skill that demonstrates filesystem-read capability
Reads ./demo.txt
"""

import skill_component.exports
import skill_component.imports.filesystem_read

class Skill(skill_component.exports.Skill):
    def run(self) -> str:
        try:
            import filesystem_read
            content = filesystem_read.read_file("./demo.txt")
            if isinstance(content, str):
                return f"✅ Successfully read demo.txt:\\n{content}"
            else:
                return f"❌ Read failed: {content}"
        except Exception as e:
            return f"Error: {str(e)}"