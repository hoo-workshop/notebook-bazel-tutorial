import unittest

from utilities.adder import add


class AddTest(unittest.TestCase):
    def test_adds_two_positive_numbers(self):
        self.assertEqual(add(1, 1), 2)

    def test_adds_negative_numbers(self):
        self.assertEqual(add(-2, -3), -5)


if __name__ == "__main__":
    unittest.main()
