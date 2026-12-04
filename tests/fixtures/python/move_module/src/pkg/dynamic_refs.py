import importlib
from unittest import mock


def load():
    return importlib.import_module("pkg.old")


def replace_widget():
    return mock.patch("pkg.old.Widget")
