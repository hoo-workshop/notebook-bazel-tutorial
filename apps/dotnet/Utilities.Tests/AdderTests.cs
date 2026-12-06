using NUnit.Framework;
using Utilities;

namespace Utilities.Tests;

[TestFixture]
public class AdderTests
{
    [Test]
    public void AddsTwoPositiveNumbers()
    {
        Assert.That(Adder.Add(1, 1), Is.EqualTo(2));
    }

    [Test]
    public void AddsNegativeNumbers()
    {
        Assert.That(Adder.Add(-2, -3), Is.EqualTo(-5));
    }
}
