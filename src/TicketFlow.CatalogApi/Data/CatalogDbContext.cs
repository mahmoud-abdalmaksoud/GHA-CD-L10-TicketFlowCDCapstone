using Microsoft.EntityFrameworkCore;

namespace TicketFlow.CatalogApi.Models;

public sealed class EventCategory
{
    public int Id { get; set; }
    public string Name { get; set; } = string.Empty;
}

public sealed class EventItem
{
    public int Id { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Venue { get; set; } = string.Empty;
    public decimal TicketPrice { get; set; }
    public DateTime EventDateUtc { get; set; }
    public int CategoryId { get; set; }
    public EventCategory? Category { get; set; }
}

public sealed class CatalogDbContext(DbContextOptions<CatalogDbContext> options) : DbContext(options)
{
    public DbSet<EventCategory> EventCategories => Set<EventCategory>();
    public DbSet<EventItem> Events => Set<EventItem>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<EventCategory>(e =>
        {
            e.ToTable("EventCategories", "catalog");
            e.HasKey(x => x.Id);
            e.Property(x => x.Name).HasMaxLength(100).IsRequired();
            e.HasData(
                new EventCategory { Id = 1, Name = "Concerts" },
                new EventCategory { Id = 2, Name = "Tech Conferences" },
                new EventCategory { Id = 3, Name = "Sports" }
            );
        });

        modelBuilder.Entity<EventItem>(e =>
        {
            e.ToTable("Events", "catalog");
            e.HasKey(x => x.Id);
            e.Property(x => x.Title).HasMaxLength(200).IsRequired();
            e.Property(x => x.Venue).HasMaxLength(200).IsRequired();
            e.Property(x => x.TicketPrice).HasPrecision(10, 2);
            e.HasOne(x => x.Category).WithMany().HasForeignKey(x => x.CategoryId);
        });
    }
}
