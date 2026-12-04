from unittest import mock

from pkg import core
from pkg.core import calculate


def use_compute():
    direct = calculate(3)
    with mock.patch("pkg.core.compute"):
        return direct + core.calculate(4)
