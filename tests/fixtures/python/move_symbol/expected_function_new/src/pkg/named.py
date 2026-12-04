from .models import Widget as Relative
from .models import LIMIT, Widget as Mixed
from pkg import Widget as Reexported
from pkg.models import Widget
from pkg.models import Widget as Alias
from pkg.builders import build


def load():
    from .models import Widget as Nested

    return [Widget(), Relative(), Mixed(), Reexported(), Alias(), Nested(), build()], LIMIT
