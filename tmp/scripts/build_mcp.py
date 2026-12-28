# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp>=1,<2"]
# ///


# uv run --script ./tmp/scripts/build_mcp.py

import subprocess
import sys
from pathlib import Path

from mcp.server.fastmcp import FastMCP

server = FastMCP("hello")
SCRIPT_PATH = Path(__file__).resolve().with_name("build.sh")


@server.tool()
def hello() -> str:
    """Return a greeting."""
    print("Hello request received", file=sys.stderr, flush=True)
    return "Hello"


@server.tool()
def build() -> int:
    """Run the predefined script and return its exit status."""
    result = subprocess.run(["bash", str(SCRIPT_PATH)], stdout=sys.stderr, check=False)
    return result.returncode


if __name__ == "__main__":
    server.run(transport="streamable-http")
