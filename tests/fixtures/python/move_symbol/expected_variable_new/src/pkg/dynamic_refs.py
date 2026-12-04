from unittest import mock


def patch_widget():
    return mock.patch("pkg.models.Widget")
