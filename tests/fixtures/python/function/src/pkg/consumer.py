from unittest import mock

from pkg import core
from pkg.core import compute


def use_compute():
    direct = compute(3)
    with mock.patch("pkg.core.compute"):
        return direct + core.compute(4)
