from shop.labels import SUFFIX
from shop.inventory.models import Cart
from shop.labels import describe

print(describe(Cart("tea").item) + SUFFIX)
