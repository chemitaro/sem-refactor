from .helpers import Widget as Relative
from .models import LIMIT
from .helpers import Widget as Mixed
from pkg import Widget as Reexported
from pkg.helpers import Widget
from pkg.helpers import Widget as Alias
from pkg.models import build


def load():
    from .helpers import Widget as Nested

    return [Widget(), Relative(), Mixed(), Reexported(), Alias(), Nested(), build()], LIMIT
