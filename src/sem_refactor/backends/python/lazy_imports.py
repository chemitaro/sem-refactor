"""Update module bindings before Rope can hoist a lazy import."""

import ast

from .source import try_parse_module


def _qualified(node: ast.expr) -> str | None:
    if isinstance(node, ast.Name):
        return node.id
    if isinstance(node, ast.Attribute) and (parent := _qualified(node.value)):
        return f"{parent}.{node.attr}"
    return None


def rewrite_imports(source: str, old: str, new: str) -> str:
    tree = try_parse_module(source)
    if tree is None or old == new:
        return source
    parent, _, name = old.rpartition(".")
    destination, _, leaf = new.rpartition(".")
    edits: dict[ast.alias | ast.ImportFrom | ast.Attribute, str] = {}
    # A dotted alias can itself have the old module's name. Rope sometimes
    # expands that binding into an invalid dotted 'as' target.
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for item in node.names:
                if item.name == old and item.asname:
                    edits[item] = f"{new} as {item.asname}"

    for function in ast.walk(tree):
        if not isinstance(function, ast.FunctionDef | ast.AsyncFunctionDef):
            continue
        pending: list[ast.AST] = list(function.body)
        references: list[ast.Attribute] = []
        bare = False
        while pending:
            node = pending.pop()
            if isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef | ast.ClassDef | ast.Lambda):
                continue
            pending.extend(ast.iter_child_nodes(node))
            if isinstance(node, ast.ImportFrom) and not node.level and node.module == parent:
                if len(node.names) == 1 and node.names[0].name == name:
                    binding = node.names[0].asname or name
                    prefix = f"from {destination} import " if destination else "import "
                    edits[node] = prefix + leaf + (f" as {binding}" if binding != leaf else "")
            elif isinstance(node, ast.Import) and parent:
                for item in node.names:
                    if item.name == old and not item.asname:
                        edits[item] = new
                        bare = True
            elif isinstance(node, ast.Attribute) and _qualified(node) == old:
                references.append(node)
        if bare:
            for reference in references:
                edits[reference] = new

    if not edits:
        return source
    # AST columns count UTF-8 bytes even for other source encodings.
    data = source.encode()
    starts = [0]
    for line in data.split(b"\n"):
        starts.append(starts[-1] + len(line) + 1)
    for target in sorted(edits, key=lambda n: (n.lineno, n.col_offset), reverse=True):
        assert target.end_lineno is not None and target.end_col_offset is not None
        start = starts[target.lineno - 1] + target.col_offset
        end = starts[target.end_lineno - 1] + target.end_col_offset
        data = data[:start] + edits[target].encode() + data[end:]
    return data.decode()
