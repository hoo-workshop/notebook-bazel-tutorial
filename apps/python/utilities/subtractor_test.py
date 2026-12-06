import unittest

from utilities.subtractor import subtract


class SubtractTest(unittest.TestCase):
    def test_subtracts_smaller_from_larger(self):
        self.assertEqual(subtract(3, 1), 2)

    def test_subtracts_to_negative(self):
        self.assertEqual(subtract(1, 3), -2)


if __name__ == "__main__":
    unittest.main()
