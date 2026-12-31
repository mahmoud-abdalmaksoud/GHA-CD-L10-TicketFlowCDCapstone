using TicketFlow.OrderingApi.Models;
using Xunit;

namespace TicketFlow.UnitTests;

public sealed class OrderPricingTests
{
    [Fact]
    public void CalculateTotal_WithoutFlashDiscount_ReturnsFullSubtotal()
    {
        var total = OrderPricingCalculator.CalculateTotal(unitPrice: 50.00m, quantity: 3, flashDiscountEnabled: false);
        Assert.Equal(150.00m, total);
    }

    [Fact]
    public void CalculateTotal_WithFlashDiscount_AppliesFifteenPercentDiscount()
    {
        var total = OrderPricingCalculator.CalculateTotal(unitPrice: 100.00m, quantity: 2, flashDiscountEnabled: true);
        Assert.Equal(170.00m, total);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-2)]
    public void CalculateTotal_InvalidQuantity_ThrowsArgumentOutOfRange(int invalidQty)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() =>
            OrderPricingCalculator.CalculateTotal(unitPrice: 25.00m, quantity: invalidQty, flashDiscountEnabled: false));
    }
}
