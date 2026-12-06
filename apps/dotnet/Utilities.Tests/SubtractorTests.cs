using NUnit.Framework;
using Utilities;

namespace Utilities.Tests;

[TestFixture]
public class SubtractorTests
{
    [Test]
    public void SubtractsSmallerFromLarger()
    {
        Assert.That(Subtractor.Subtract(3, 1), Is.EqualTo(2));
    }

    [Test]
    public void SubtractsToNegative()
    {
        Assert.That(Subtractor.Subtract(1, 3), Is.EqualTo(-2));
    }
}
