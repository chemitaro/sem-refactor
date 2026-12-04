import pkg.models
import pkg.models as renamed
from . import models as relative
from pkg import models


def load():
    return [pkg.models.Widget(), renamed.Widget(), relative.Widget(), models.Widget()]
