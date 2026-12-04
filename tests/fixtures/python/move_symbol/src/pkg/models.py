import math

from extlib import OFFSET, marked

from pkg.base import Base


# Public model used by both re-exports.
@marked
class Widget(Base):
    def score(self):
        return OFFSET + 2


def build():
    return Widget()


LIMIT = 10
MODEL_VERSION = 1
