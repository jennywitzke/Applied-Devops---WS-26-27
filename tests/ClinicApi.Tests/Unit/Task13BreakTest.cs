using Xunit;

namespace ClinicApi.Tests.Unit;

[Trait("Category", "Unit")]
public class Task13BreakTest
{
    [Fact]
    public void DeliberateFailureForTask13() => Assert.True(false, "Deliberate failure for Lab 10 Task 1.3");
}
