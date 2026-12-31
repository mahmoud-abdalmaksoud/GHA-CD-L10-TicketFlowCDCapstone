using Microsoft.EntityFrameworkCore;

namespace TicketFlow.OrderingApi.Models;

public sealed class TicketOrder
{
    public int Id { get; set; }
    public int EventId { get; set; }
    public string EventTitle { get; set; } = string.Empty;
    public string CustomerName { get; set; } = string.Empty;
    public string? FirstName { get; set; }
    public string? LastName { get; set; }
    public int Quantity { get; set; }
    public decimal TotalPrice { get; set; }
    public DateTime CreatedAtUtc { get; set; } = DateTime.UtcNow;
}

public static class OrderPricingCalculator
{
    public static decimal CalculateTotal(decimal unitPrice, int quantity, bool flashDiscountEnabled)
    {
        if (quantity <= 0) throw new ArgumentOutOfRangeException(nameof(quantity), "Quantity must be positive.");
        if (unitPrice < 0) throw new ArgumentOutOfRangeException(nameof(unitPrice), "Unit price cannot be negative.");

        var subtotal = unitPrice * quantity;
        return flashDiscountEnabled ? Math.Round(subtotal * 0.85m, 2) : subtotal;
    }
}

public sealed class OrderingDbContext(DbContextOptions<OrderingDbContext> options) : DbContext(options)
{
    public DbSet<TicketOrder> Orders => Set<TicketOrder>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<TicketOrder>(e =>
        {
            e.ToTable("Orders", "ordering");
            e.HasKey(x => x.Id);
            e.Property(x => x.EventTitle).HasMaxLength(200).IsRequired();
            e.Property(x => x.CustomerName).HasMaxLength(200).IsRequired();
            e.Property(x => x.FirstName).HasMaxLength(100);
            e.Property(x => x.LastName).HasMaxLength(100);
            e.Property(x => x.TotalPrice).HasPrecision(10, 2);
        });
    }
}
