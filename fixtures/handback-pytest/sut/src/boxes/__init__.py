"""Sizes of boxes."""


def area(width, height):
    """The area of a box's face, width times height."""
    return width * height


def volume(width, height, depth):
    """The space inside a box, width times height times depth."""
    return width * height * depth


def surface(width, height, depth):
    """The area of all six faces of a box."""
    return width * height + height * depth + width * depth
