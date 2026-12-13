using Xunit;

public class UnitFailureDrillTests
{
    [Fact]
    [Trait("Category", "Unit")]
    public void DeliberateFailure() => Assert.True(false, "Lab 10 Task 6 failure drill");
}
