class A:
    def execute(self):
        return "a"


class B:
    def run(self):
        return "b"


def known_a():
    return A().execute()


def known_b():
    b = B()
    return b.run()


def from_annotation(a: A):
    return a.run()
