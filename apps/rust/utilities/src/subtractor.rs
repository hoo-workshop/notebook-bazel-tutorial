pub fn subtract(a: i32, b: i32) -> i32 {
    a - b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn subtracts_smaller_from_larger() {
        assert_eq!(subtract(3, 1), 2);
    }

    #[test]
    fn subtracts_to_negative() {
        assert_eq!(subtract(1, 3), -2);
    }
}
