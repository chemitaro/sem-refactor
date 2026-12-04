from .widgets import Widget as Relative
from .models import LIMIT
from .widgets import Widget as Mixed
from pkg import Widget as Reexported
from pkg.widgets import Widget
from pkg.widgets import Widget as Alias
from pkg.models import build


def load():
    from .widgets import Widget as Nested

    return [Widget(), Relative(), Mixed(), Reexported(), Alias(), Nested(), build()], LIMIT
