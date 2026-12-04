from .models import Widget as Relative
from .models import Widget as Mixed
from .settings import LIMIT
from pkg import Widget as Reexported
from pkg.models import Widget
from pkg.models import Widget as Alias
from pkg.models import build


def load():
    from .models import Widget as Nested

    return [Widget(), Relative(), Mixed(), Reexported(), Alias(), Nested(), build()], LIMIT
