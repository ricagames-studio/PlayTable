"""Two real backend services. Never put the server key in a Godot environment."""
from contextlib import contextmanager
from pathlib import Path
import secrets

from run_rooms_network import Server


@contextmanager
def verified_rooms(base):
    inbox = Path(base) / "results"
    inbox.mkdir(exist_ok=True)
    private = {"PLAYTABLE_PROGRESS_SECRET": secrets.token_hex(32), "PLAYTABLE_RESULTS_DIR": str(inbox)}
    with Server(private) as server:
        yield private, server.api
