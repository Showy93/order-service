#!/usr/bin/env bash
# =============================================================================
#  gen_part1.sh — Shared Kernel + Domain Layer
# =============================================================================
set -euo pipefail

# write_file() and TARGET are exported by generate.sh.
# When running standalone, define them here:
if [ -z "${TARGET:-}" ]; then
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  TARGET="${ROOT}/order-service"
  write_file() { local p="$1"; local f="$TARGET/$p"; mkdir -p "$(dirname "$f")"; cat > "$f"; }
fi

# ══════════════════════════════════════════════════════════════════════════════
#  SHARED KERNEL
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-shared-kernel/src/main/java/com/example/order/shared/aggregate/AggregateRoot.java" << 'JAVA'
package com.example.order.shared.aggregate;

import com.example.order.shared.event.DomainEventBase;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

public abstract class AggregateRoot {

    private long version = 0L;
    private final transient List<DomainEventBase> domainEvents = new ArrayList<>();

    protected void registerEvent(DomainEventBase event) { domainEvents.add(event); }

    public List<DomainEventBase> getDomainEvents() { return Collections.unmodifiableList(domainEvents); }

    public void clearDomainEvents() { domainEvents.clear(); }

    public long getVersion() { return version; }

    public void incrementVersion() { this.version++; }

    public void restoreVersion(long version) { this.version = version; }
}
JAVA

write_file "order-shared-kernel/src/main/java/com/example/order/shared/valueobject/AggregateId.java" << 'JAVA'
package com.example.order.shared.valueobject;

import java.util.Objects;
import java.util.UUID;

public abstract class AggregateId {

    private final UUID value;

    protected AggregateId(UUID value) {
        this.value = Objects.requireNonNull(value, "Aggregate id value must not be null");
    }

    public UUID getValue()   { return value; }
    public String asString() { return value.toString(); }

    @Override
    public boolean equals(Object o) {
        if (this == o) return true;
        if (o == null || getClass() != o.getClass()) return false;
        return value.equals(((AggregateId) o).value);
    }

    @Override public int hashCode()    { return Objects.hash(getClass(), value); }
    @Override public String toString() { return getClass().getSimpleName() + "(" + value + ")"; }
}
JAVA

write_file "order-shared-kernel/src/main/java/com/example/order/shared/valueobject/IdempotencyKey.java" << 'JAVA'
package com.example.order.shared.valueobject;

import java.util.Objects;
import java.util.UUID;

public final class IdempotencyKey {

    private final String value;

    private IdempotencyKey(String value) {
        if (value == null || value.isBlank()) throw new IllegalArgumentException("IdempotencyKey must not be blank");
        if (value.length() > 128)            throw new IllegalArgumentException("IdempotencyKey must not exceed 128 characters");
        this.value = value;
    }

    public static IdempotencyKey of(String value)  { return new IdempotencyKey(value); }
    public static IdempotencyKey generate()        { return new IdempotencyKey(UUID.randomUUID().toString()); }

    public String getValue() { return value; }

    @Override public boolean equals(Object o) { return o instanceof IdempotencyKey k && value.equals(k.value); }
    @Override public int hashCode()           { return Objects.hash(value); }
    @Override public String toString()        { return "IdempotencyKey(" + value + ")"; }
}
JAVA

write_file "order-shared-kernel/src/main/java/com/example/order/shared/event/DomainEventBase.java" << 'JAVA'
package com.example.order.shared.event;

import java.time.Instant;
import java.util.Objects;
import java.util.UUID;

public abstract class DomainEventBase {

    private final UUID    eventId;
    private final String  aggregateId;
    private final String  aggregateType;
    private final Instant occurredOn;
    private final int     eventVersion;
    private final String  correlationId;
    private final String  causationId;

    protected DomainEventBase(String aggregateId, String aggregateType, int eventVersion,
                               String correlationId, String causationId) {
        this.eventId       = UUID.randomUUID();
        this.aggregateId   = Objects.requireNonNull(aggregateId,   "aggregateId must not be null");
        this.aggregateType = Objects.requireNonNull(aggregateType, "aggregateType must not be null");
        this.occurredOn    = Instant.now();
        this.eventVersion  = eventVersion;
        this.correlationId = correlationId;
        this.causationId   = causationId;
    }

    protected DomainEventBase(String aggregateId, String aggregateType, int eventVersion) {
        this(aggregateId, aggregateType, eventVersion, null, null);
    }

    public UUID    getEventId()        { return eventId; }
    public String  getAggregateId()    { return aggregateId; }
    public String  getAggregateType()  { return aggregateType; }
    public Instant getOccurredOn()     { return occurredOn; }
    public int     getEventVersion()   { return eventVersion; }
    public String  getCorrelationId()  { return correlationId; }
    public String  getCausationId()    { return causationId; }
    public String  getEventType()      { return getClass().getSimpleName(); }

    @Override public String toString() {
        return "%s{eventId=%s, aggregateId=%s, occurredOn=%s}".formatted(getEventType(), eventId, aggregateId, occurredOn);
    }
}
JAVA

write_file "order-shared-kernel/src/main/java/com/example/order/shared/event/DomainEventVersion.java" << 'JAVA'
package com.example.order.shared.event;

import java.lang.annotation.*;

@Target(ElementType.TYPE)
@Retention(RetentionPolicy.RUNTIME)
@Documented
public @interface DomainEventVersion {
    int value() default 1;
}
JAVA

write_file "order-shared-kernel/src/main/java/com/example/order/shared/validation/SelfValidating.java" << 'JAVA'
package com.example.order.shared.validation;

import jakarta.validation.ConstraintViolation;
import jakarta.validation.ConstraintViolationException;
import jakarta.validation.Validation;
import jakarta.validation.Validator;
import java.util.Set;

public abstract class SelfValidating<T> {

    private static final Validator VALIDATOR =
            Validation.buildDefaultValidatorFactory().getValidator();

    @SuppressWarnings("unchecked")
    protected void validateSelf() {
        Set<ConstraintViolation<T>> violations = VALIDATOR.validate((T) this);
        if (!violations.isEmpty()) {
            throw new ConstraintViolationException(
                    "Validation failed for " + getClass().getSimpleName(), violations);
        }
    }
}
JAVA

write_file "order-shared-kernel/src/main/java/com/example/order/shared/module-info.java" << 'JAVA'
module com.example.order.shared {
    requires jakarta.validation;
    exports com.example.order.shared.aggregate;
    exports com.example.order.shared.event;
    exports com.example.order.shared.valueobject;
    exports com.example.order.shared.validation;
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  DOMAIN — shared
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-domain/src/main/java/com/example/order/domain/shared/valueobject/Money.java" << 'JAVA'
package com.example.order.domain.shared.valueobject;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.Currency;
import java.util.Objects;

public final class Money {

    public static final Money ZERO_PLN = Money.of(BigDecimal.ZERO, Currency.getInstance("PLN"));
    public static final Money ZERO_EUR = Money.of(BigDecimal.ZERO, Currency.getInstance("EUR"));

    private final BigDecimal amount;
    private final Currency   currency;

    private Money(BigDecimal amount, Currency currency) {
        Objects.requireNonNull(amount,   "amount must not be null");
        Objects.requireNonNull(currency, "currency must not be null");
        if (amount.compareTo(BigDecimal.ZERO) < 0) throw new IllegalArgumentException("Money amount must not be negative: " + amount);
        this.amount   = amount.setScale(2, RoundingMode.HALF_UP);
        this.currency = currency;
    }

    public static Money of(BigDecimal amount, Currency currency) { return new Money(amount, currency); }
    public static Money of(String amount, String currencyCode)   { return new Money(new BigDecimal(amount), Currency.getInstance(currencyCode)); }

    public Money add(Money o)               { assertSameCurrency(o); return new Money(amount.add(o.amount), currency); }
    public Money subtract(Money o)          { assertSameCurrency(o); BigDecimal r = amount.subtract(o.amount); if (r.compareTo(BigDecimal.ZERO) < 0) throw new IllegalArgumentException("Result would be negative"); return new Money(r, currency); }
    public Money multiply(BigDecimal factor){ if (factor.compareTo(BigDecimal.ZERO) < 0) throw new IllegalArgumentException("Factor must not be negative"); return new Money(amount.multiply(factor), currency); }
    public Money multiply(int factor)       { return multiply(BigDecimal.valueOf(factor)); }

    public boolean isGreaterThan(Money o)             { assertSameCurrency(o); return amount.compareTo(o.amount) > 0; }
    public boolean isGreaterThanOrEqualTo(Money o)    { assertSameCurrency(o); return amount.compareTo(o.amount) >= 0; }
    public boolean isZero()                           { return amount.compareTo(BigDecimal.ZERO) == 0; }

    public BigDecimal getAmount()    { return amount; }
    public Currency   getCurrency()  { return currency; }
    public String getCurrencyCode()  { return currency.getCurrencyCode(); }

    private void assertSameCurrency(Money o) { if (!currency.equals(o.currency)) throw new IllegalArgumentException("Currency mismatch: " + currency + " vs " + o.currency); }

    @Override public boolean equals(Object o) { if (!(o instanceof Money m)) return false; return amount.compareTo(m.amount) == 0 && currency.equals(m.currency); }
    @Override public int    hashCode()        { return Objects.hash(amount.stripTrailingZeros(), currency); }
    @Override public String toString()        { return amount.toPlainString() + " " + currency.getCurrencyCode(); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/shared/event/DomainEvent.java" << 'JAVA'
package com.example.order.domain.shared.event;

import java.time.Instant;
import java.util.UUID;

public interface DomainEvent {
    UUID    getEventId();
    String  getAggregateId();
    String  getAggregateType();
    Instant getOccurredOn();
    int     getEventVersion();
    String  getEventType();
    String  getCorrelationId();
    String  getCausationId();
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/shared/event/DomainEventPublisher.java" << 'JAVA'
package com.example.order.domain.shared.event;

import java.util.List;

public interface DomainEventPublisher {
    void publish(DomainEvent event);
    default void publishAll(List<? extends DomainEvent> events) { events.forEach(this::publish); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/shared/event/DomainEventRegistry.java" << 'JAVA'
package com.example.order.domain.shared.event;

import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;

public final class DomainEventRegistry {

    private final Map<String, Class<? extends DomainEvent>> registry = new ConcurrentHashMap<>();

    public void register(String typeName, Class<? extends DomainEvent> eventClass) {
        Class<? extends DomainEvent> existing = registry.putIfAbsent(typeName, eventClass);
        if (existing != null && !existing.equals(eventClass))
            throw new IllegalStateException("Event type '" + typeName + "' already registered with " + existing.getName());
    }

    public Optional<Class<? extends DomainEvent>> resolve(String typeName)  { return Optional.ofNullable(registry.get(typeName)); }
    public Class<? extends DomainEvent> resolveOrThrow(String typeName)     { return resolve(typeName).orElseThrow(() -> new IllegalArgumentException("Unknown event type: " + typeName)); }
    public int size()                                                        { return registry.size(); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/shared/event/EventUpcaster.java" << 'JAVA'
package com.example.order.domain.shared.event;

import java.util.Map;

public interface EventUpcaster {
    String getEventType();
    int    getFromVersion();
    int    getToVersion();
    Map<String, Object> upcast(Map<String, Object> payload);
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/shared/specification/Specification.java" << 'JAVA'
package com.example.order.domain.shared.specification;

@FunctionalInterface
public interface Specification<T> {
    boolean isSatisfiedBy(T candidate);
    default Specification<T> and(Specification<T> other) { return c -> isSatisfiedBy(c) && other.isSatisfiedBy(c); }
    default Specification<T> or(Specification<T> other)  { return c -> isSatisfiedBy(c) || other.isSatisfiedBy(c); }
    default Specification<T> not()                       { return c -> !isSatisfiedBy(c); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/shared/specification/CompositeSpecification.java" << 'JAVA'
package com.example.order.domain.shared.specification;

public abstract class CompositeSpecification<T> implements Specification<T> {
    public abstract String describeViolation(T candidate);
    public final boolean isNotSatisfiedBy(T candidate) { return !isSatisfiedBy(candidate); }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  DOMAIN — Order aggregate
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-domain/src/main/java/com/example/order/domain/order/valueobject/OrderId.java" << 'JAVA'
package com.example.order.domain.order.valueobject;

import com.example.order.shared.valueobject.AggregateId;
import java.util.UUID;

public final class OrderId extends AggregateId {
    public OrderId(UUID value)         { super(value); }
    public static OrderId generate()   { return new OrderId(UUID.randomUUID()); }
    public static OrderId of(UUID u)   { return new OrderId(u); }
    public static OrderId of(String s) { return new OrderId(UUID.fromString(s)); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/valueobject/OrderStatus.java" << 'JAVA'
package com.example.order.domain.order.valueobject;

public enum OrderStatus {
    DRAFT, PLACED, CONFIRMED, SHIPPED, DELIVERED, CANCELLED;
    public boolean isTerminal()    { return this == DELIVERED || this == CANCELLED; }
    public boolean isCancellable() { return this == DRAFT || this == PLACED || this == CONFIRMED; }
    public boolean canBeShipped()  { return this == CONFIRMED; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/valueobject/Quantity.java" << 'JAVA'
package com.example.order.domain.order.valueobject;

import java.util.Objects;

public final class Quantity {
    private static final int MAX = 10_000;
    private final int value;
    private Quantity(int value) {
        if (value < 1)    throw new IllegalArgumentException("Quantity must be >= 1, got: " + value);
        if (value > MAX)  throw new IllegalArgumentException("Quantity must not exceed " + MAX);
        this.value = value;
    }
    public static Quantity of(int value)         { return new Quantity(value); }
    public int getValue()                        { return value; }
    public Quantity add(Quantity o)              { return Quantity.of(value + o.value); }
    public boolean isGreaterThan(Quantity o)     { return value > o.value; }
    @Override public boolean equals(Object o)    { return o instanceof Quantity q && value == q.value; }
    @Override public int    hashCode()           { return Objects.hash(value); }
    @Override public String toString()           { return "Quantity(" + value + ")"; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/valueobject/ProductId.java" << 'JAVA'
package com.example.order.domain.order.valueobject;

import com.example.order.shared.valueobject.AggregateId;
import java.util.UUID;

public final class ProductId extends AggregateId {
    public ProductId(UUID value)         { super(value); }
    public static ProductId of(UUID u)   { return new ProductId(u); }
    public static ProductId of(String s) { return new ProductId(UUID.fromString(s)); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/valueobject/SKU.java" << 'JAVA'
package com.example.order.domain.order.valueobject;

import java.util.Objects;
import java.util.regex.Pattern;

public final class SKU {
    private static final Pattern VALID = Pattern.compile("^[A-Z0-9][A-Z0-9\\-]{2,49}$");
    private final String value;
    private SKU(String v) {
        Objects.requireNonNull(v, "SKU must not be null");
        String n = v.trim().toUpperCase();
        if (!VALID.matcher(n).matches()) throw new IllegalArgumentException("Invalid SKU: " + v);
        this.value = n;
    }
    public static SKU of(String v)       { return new SKU(v); }
    public String getValue()             { return value; }
    @Override public boolean equals(Object o) { return o instanceof SKU s && value.equals(s.value); }
    @Override public int    hashCode()        { return Objects.hash(value); }
    @Override public String toString()        { return "SKU(" + value + ")"; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/aggregate/OrderLine.java" << 'JAVA'
package com.example.order.domain.order.aggregate;

import com.example.order.domain.order.valueobject.ProductId;
import com.example.order.domain.order.valueobject.Quantity;
import com.example.order.domain.order.valueobject.SKU;
import com.example.order.domain.shared.valueobject.Money;
import java.util.Objects;
import java.util.UUID;

public final class OrderLine {
    private final UUID      lineId;
    private final ProductId productId;
    private final SKU       sku;
    private       Quantity  quantity;
    private final Money     unitPrice;

    OrderLine(UUID lineId, ProductId productId, SKU sku, Quantity quantity, Money unitPrice) {
        this.lineId    = Objects.requireNonNull(lineId);
        this.productId = Objects.requireNonNull(productId);
        this.sku       = Objects.requireNonNull(sku);
        this.quantity  = Objects.requireNonNull(quantity);
        this.unitPrice = Objects.requireNonNull(unitPrice);
    }

    static OrderLine create(ProductId productId, SKU sku, Quantity quantity, Money unitPrice) {
        return new OrderLine(UUID.randomUUID(), productId, sku, quantity, unitPrice);
    }

    void changeQuantity(Quantity q) { this.quantity = Objects.requireNonNull(q); }

    public Money getLineTotal()     { return unitPrice.multiply(quantity.getValue()); }
    public UUID      getLineId()    { return lineId; }
    public ProductId getProductId() { return productId; }
    public SKU       getSku()       { return sku; }
    public Quantity  getQuantity()  { return quantity; }
    public Money     getUnitPrice() { return unitPrice; }

    @Override public boolean equals(Object o) { return o instanceof OrderLine l && lineId.equals(l.lineId); }
    @Override public int    hashCode()        { return Objects.hash(lineId); }
    @Override public String toString()        { return "OrderLine{lineId=%s, sku=%s, qty=%s}".formatted(lineId, sku, quantity); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/aggregate/Order.java" << 'JAVA'
package com.example.order.domain.order.aggregate;

import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.event.*;
import com.example.order.domain.order.exception.InvalidOrderStateException;
import com.example.order.domain.order.valueobject.*;
import com.example.order.domain.shared.valueobject.Money;
import com.example.order.shared.aggregate.AggregateRoot;
import java.time.Instant;
import java.util.*;

public class Order extends AggregateRoot {

    private final OrderId    id;
    private final CustomerId customerId;
    private final List<OrderLine> lines;
    private OrderStatus status;
    private Money   discount;
    private String  cancellationReason;
    private final Instant createdAt;
    private Instant updatedAt;

    private Order(OrderId id, CustomerId customerId) {
        this.id         = Objects.requireNonNull(id);
        this.customerId = Objects.requireNonNull(customerId);
        this.lines      = new ArrayList<>();
        this.status     = OrderStatus.DRAFT;
        this.discount   = Money.ZERO_PLN;
        this.createdAt  = Instant.now();
        this.updatedAt  = createdAt;
    }

    public static Order createDraft(OrderId id, CustomerId customerId) { return new Order(id, customerId); }

    public void addLine(ProductId productId, SKU sku, Quantity quantity, Money unitPrice) {
        requireStatus(OrderStatus.DRAFT, "add lines to");
        OrderLine line = OrderLine.create(productId, sku, quantity, unitPrice);
        lines.add(line);
        touch();
        registerEvent(new OrderLineAdded(id.asString(), line.getLineId(), productId.asString(), sku.getValue(), quantity.getValue(), unitPrice));
    }

    public void removeLine(UUID lineId) {
        requireStatus(OrderStatus.DRAFT, "remove lines from");
        OrderLine removed = findLineOrThrow(lineId);
        lines.remove(removed);
        touch();
        registerEvent(new OrderLineRemoved(id.asString(), lineId));
    }

    public void updateLineQuantity(UUID lineId, Quantity newQuantity) {
        requireStatus(OrderStatus.DRAFT, "update line quantity in");
        findLineOrThrow(lineId).changeQuantity(newQuantity);
        touch();
    }

    public void place() {
        requireStatus(OrderStatus.DRAFT, "place");
        if (lines.isEmpty()) throw new InvalidOrderStateException("Cannot place an order with no lines");
        status = OrderStatus.PLACED;
        touch();
        registerEvent(new OrderPlaced(id.asString(), customerId.asString(), calculateTotal(), lines));
    }

    public void applyDiscount(Money discount) {
        if (status != OrderStatus.PLACED && status != OrderStatus.CONFIRMED)
            throw new InvalidOrderStateException("Discount can only be applied to PLACED or CONFIRMED orders");
        this.discount = Objects.requireNonNull(discount);
        touch();
    }

    public void confirm() { requireStatus(OrderStatus.PLACED, "confirm"); status = OrderStatus.CONFIRMED; touch(); }

    public void ship() {
        requireStatus(OrderStatus.CONFIRMED, "ship");
        status = OrderStatus.SHIPPED;
        touch();
        registerEvent(new OrderShipped(id.asString(), customerId.asString(), Instant.now()));
    }

    public void deliver() { requireStatus(OrderStatus.SHIPPED, "deliver"); status = OrderStatus.DELIVERED; touch(); }

    public void cancel(String reason) {
        if (!status.isCancellable()) throw new InvalidOrderStateException("Order " + id + " cannot be cancelled in status " + status);
        status = OrderStatus.CANCELLED;
        cancellationReason = reason;
        touch();
        registerEvent(new OrderCancelled(id.asString(), customerId.asString(), reason));
    }

    public Money calculateGrossTotal() { return lines.stream().map(OrderLine::getLineTotal).reduce(Money.ZERO_PLN, Money::add); }
    public Money calculateTotal()      { Money g = calculateGrossTotal(); if (discount.isZero()) return g; return g.isGreaterThan(discount) ? g.subtract(discount) : Money.ZERO_PLN; }

    public OrderId    getId()                 { return id; }
    public CustomerId getCustomerId()         { return customerId; }
    public OrderStatus getStatus()            { return status; }
    public Money   getDiscount()              { return discount; }
    public String  getCancellationReason()    { return cancellationReason; }
    public Instant getCreatedAt()             { return createdAt; }
    public Instant getUpdatedAt()             { return updatedAt; }
    public List<OrderLine> getLines()         { return Collections.unmodifiableList(lines); }

    private void requireStatus(OrderStatus expected, String op) {
        if (status != expected) throw new InvalidOrderStateException("Cannot %s order %s in status %s (expected %s)".formatted(op, id, status, expected));
    }
    private OrderLine findLineOrThrow(UUID lineId) {
        return lines.stream().filter(l -> l.getLineId().equals(lineId)).findFirst()
                .orElseThrow(() -> new InvalidOrderStateException("Line " + lineId + " not found in order " + id));
    }
    private void touch() { updatedAt = Instant.now(); }
}
JAVA

# ── Order events ──────────────────────────────────────────────────────────────

write_file "order-domain/src/main/java/com/example/order/domain/order/event/OrderPlaced.java" << 'JAVA'
package com.example.order.domain.order.event;

import com.example.order.domain.order.aggregate.OrderLine;
import com.example.order.domain.shared.valueobject.Money;
import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;
import java.util.List;

@DomainEventVersion(1)
public final class OrderPlaced extends DomainEventBase {
    private final String customerId;
    private final Money  totalAmount;
    private final List<OrderLineSnapshot> lines;

    public OrderPlaced(String orderId, String customerId, Money totalAmount, List<OrderLine> lines) {
        super(orderId, "Order", 1);
        this.customerId  = customerId;
        this.totalAmount = totalAmount;
        this.lines       = lines.stream().map(l -> new OrderLineSnapshot(l.getLineId().toString(), l.getProductId().asString(), l.getSku().getValue(), l.getQuantity().getValue(), l.getUnitPrice())).toList();
    }

    public String getCustomerId()             { return customerId; }
    public Money  getTotalAmount()            { return totalAmount; }
    public List<OrderLineSnapshot> getLines() { return lines; }

    public record OrderLineSnapshot(String lineId, String productId, String sku, int quantity, Money unitPrice) {}
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/event/OrderCancelled.java" << 'JAVA'
package com.example.order.domain.order.event;

import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;

@DomainEventVersion(1)
public final class OrderCancelled extends DomainEventBase {
    private final String customerId;
    private final String reason;
    public OrderCancelled(String orderId, String customerId, String reason) { super(orderId, "Order", 1); this.customerId = customerId; this.reason = reason; }
    public String getCustomerId() { return customerId; }
    public String getReason()     { return reason; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/event/OrderShipped.java" << 'JAVA'
package com.example.order.domain.order.event;

import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;
import java.time.Instant;

@DomainEventVersion(1)
public final class OrderShipped extends DomainEventBase {
    private final String customerId;
    private final Instant shippedAt;
    public OrderShipped(String orderId, String customerId, Instant shippedAt) { super(orderId, "Order", 1); this.customerId = customerId; this.shippedAt = shippedAt; }
    public String getCustomerId() { return customerId; }
    public Instant getShippedAt() { return shippedAt; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/event/OrderLineAdded.java" << 'JAVA'
package com.example.order.domain.order.event;

import com.example.order.domain.shared.valueobject.Money;
import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;
import java.util.UUID;

@DomainEventVersion(1)
public final class OrderLineAdded extends DomainEventBase {
    private final UUID lineId; private final String productId, sku; private final int quantity; private final Money unitPrice;
    public OrderLineAdded(String orderId, UUID lineId, String productId, String sku, int quantity, Money unitPrice) {
        super(orderId, "Order", 1); this.lineId = lineId; this.productId = productId; this.sku = sku; this.quantity = quantity; this.unitPrice = unitPrice;
    }
    public UUID   getLineId()     { return lineId; }
    public String getProductId()  { return productId; }
    public String getSku()        { return sku; }
    public int    getQuantity()   { return quantity; }
    public Money  getUnitPrice()  { return unitPrice; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/event/OrderLineRemoved.java" << 'JAVA'
package com.example.order.domain.order.event;

import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;
import java.util.UUID;

@DomainEventVersion(1)
public final class OrderLineRemoved extends DomainEventBase {
    private final UUID lineId;
    public OrderLineRemoved(String orderId, UUID lineId) { super(orderId, "Order", 1); this.lineId = lineId; }
    public UUID getLineId() { return lineId; }
}
JAVA

# ── Order specifications, policies, factory, repository, services, exceptions ──

write_file "order-domain/src/main/java/com/example/order/domain/order/specification/OrderCancellableSpec.java" << 'JAVA'
package com.example.order.domain.order.specification;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.shared.specification.CompositeSpecification;

public final class OrderCancellableSpec extends CompositeSpecification<Order> {
    @Override public boolean isSatisfiedBy(Order o) { return o.getStatus().isCancellable(); }
    @Override public String describeViolation(Order o) { return "Order " + o.getId() + " cannot be cancelled in status " + o.getStatus(); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/specification/OrderEligibleForShipmentSpec.java" << 'JAVA'
package com.example.order.domain.order.specification;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.valueobject.OrderStatus;
import com.example.order.domain.shared.specification.CompositeSpecification;

public final class OrderEligibleForShipmentSpec extends CompositeSpecification<Order> {
    @Override public boolean isSatisfiedBy(Order o) { return o.getStatus() == OrderStatus.CONFIRMED && !o.getLines().isEmpty(); }
    @Override public String describeViolation(Order o) { return "Order " + o.getId() + " is not eligible for shipment (status: " + o.getStatus() + ")"; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/policy/DiscountPolicy.java" << 'JAVA'
package com.example.order.domain.order.policy;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.shared.valueobject.Money;

public interface DiscountPolicy {
    Money  computeDiscount(Order order);
    String getPolicyName();
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/policy/BulkOrderDiscountPolicy.java" << 'JAVA'
package com.example.order.domain.order.policy;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.shared.valueobject.Money;
import java.math.BigDecimal;

public final class BulkOrderDiscountPolicy implements DiscountPolicy {
    private static final int    THRESHOLD     = 50;
    private static final BigDecimal RATE      = new BigDecimal("0.10");

    @Override
    public Money computeDiscount(Order order) {
        int qty = order.getLines().stream().mapToInt(l -> l.getQuantity().getValue()).sum();
        return qty < THRESHOLD ? Money.ZERO_PLN : order.calculateGrossTotal().multiply(RATE);
    }
    @Override public String getPolicyName() { return "BulkOrderDiscount(threshold=50,rate=10%)"; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/factory/OrderFactory.java" << 'JAVA'
package com.example.order.domain.order.factory;

import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.valueobject.OrderId;

public final class OrderFactory {
    public Order createDraft(CustomerId customerId)                              { return Order.createDraft(OrderId.generate(), customerId); }
    public Order createDraftWithId(OrderId orderId, CustomerId customerId)       { return Order.createDraft(orderId, customerId); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/repository/OrderDomainRepository.java" << 'JAVA'
package com.example.order.domain.order.repository;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.valueobject.OrderId;
import java.util.Optional;

public interface OrderDomainRepository {
    void save(Order order);
    Optional<Order> findById(OrderId id);
    Order findByIdOrThrow(OrderId id);
    boolean exists(OrderId id);
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/service/OrderPricingDomainService.java" << 'JAVA'
package com.example.order.domain.order.service;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.policy.DiscountPolicy;
import com.example.order.domain.shared.valueobject.Money;
import java.util.List;

public class OrderPricingDomainService {
    private final List<DiscountPolicy> policies;
    public OrderPricingDomainService(List<DiscountPolicy> policies) { this.policies = List.copyOf(policies); }

    public Money computeAndApplyDiscount(Order order) {
        Money best = policies.stream().map(p -> p.computeDiscount(order))
                .max((a, b) -> a.isGreaterThan(b) ? 1 : (b.isGreaterThan(a) ? -1 : 0))
                .orElse(Money.ZERO_PLN);
        if (!best.isZero()) order.applyDiscount(best);
        return order.calculateTotal();
    }
    public Money computeGrossTotal(Order order) { return order.calculateGrossTotal(); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/service/ShippingCostDomainService.java" << 'JAVA'
package com.example.order.domain.order.service;

import com.example.order.domain.customer.valueobject.Address;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.shared.valueobject.Money;
import java.math.BigDecimal;

public class ShippingCostDomainService {
    private static final Money FREE_THRESHOLD   = Money.of("199.00", "PLN");
    private static final Money DOMESTIC_RATE    = Money.of("12.99",  "PLN");
    private static final Money INTERNATIONAL_RATE = Money.of("29.99","PLN");
    private static final Money PER_ITEM_RATE    = Money.of("0.50",   "PLN");

    public Money computeShippingCost(Order order, Address address) {
        if (order.calculateTotal().isGreaterThanOrEqualTo(FREE_THRESHOLD)) return Money.ZERO_PLN;
        Money base = "PL".equalsIgnoreCase(address.countryCode()) ? DOMESTIC_RATE : INTERNATIONAL_RATE;
        int items  = order.getLines().stream().mapToInt(l -> l.getQuantity().getValue()).sum();
        return base.add(PER_ITEM_RATE.multiply(BigDecimal.valueOf(items)));
    }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/exception/InvalidOrderStateException.java" << 'JAVA'
package com.example.order.domain.order.exception;

public final class InvalidOrderStateException extends RuntimeException {
    public InvalidOrderStateException(String message)                   { super(message); }
    public InvalidOrderStateException(String message, Throwable cause)  { super(message, cause); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/order/exception/OrderNotFoundException.java" << 'JAVA'
package com.example.order.domain.order.exception;

import com.example.order.domain.order.valueobject.OrderId;

public final class OrderNotFoundException extends RuntimeException {
    private final OrderId orderId;
    public OrderNotFoundException(OrderId orderId) { super("Order not found: " + orderId); this.orderId = orderId; }
    public OrderId getOrderId() { return orderId; }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  DOMAIN — Customer aggregate
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-domain/src/main/java/com/example/order/domain/customer/valueobject/CustomerId.java" << 'JAVA'
package com.example.order.domain.customer.valueobject;

import com.example.order.shared.valueobject.AggregateId;
import java.util.UUID;

public final class CustomerId extends AggregateId {
    public CustomerId(UUID value)         { super(value); }
    public static CustomerId generate()   { return new CustomerId(UUID.randomUUID()); }
    public static CustomerId of(UUID u)   { return new CustomerId(u); }
    public static CustomerId of(String s) { return new CustomerId(UUID.fromString(s)); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/valueobject/CustomerStatus.java" << 'JAVA'
package com.example.order.domain.customer.valueobject;

public enum CustomerStatus {
    PENDING_VERIFICATION, ACTIVE, BLOCKED, CLOSED;
    public boolean isEligibleForOrders() { return this == ACTIVE; }
    public boolean isTerminal()          { return this == CLOSED; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/valueobject/Email.java" << 'JAVA'
package com.example.order.domain.customer.valueobject;

import java.util.Objects;
import java.util.regex.Pattern;

public final class Email {
    private static final Pattern P = Pattern.compile("^[a-zA-Z0-9._%+\\-]+@[a-zA-Z0-9.\\-]+\\.[a-zA-Z]{2,}$");
    private final String value;
    private Email(String v) { Objects.requireNonNull(v); String n = v.trim().toLowerCase(); if (!P.matcher(n).matches()) throw new IllegalArgumentException("Invalid email: " + v); value = n; }
    public static Email of(String v)        { return new Email(v); }
    public String getValue()                { return value; }
    @Override public boolean equals(Object o) { return o instanceof Email e && value.equals(e.value); }
    @Override public int    hashCode()        { return Objects.hash(value); }
    @Override public String toString()        { return value; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/valueobject/Address.java" << 'JAVA'
package com.example.order.domain.customer.valueobject;

import java.util.Objects;

public record Address(String street, String city, String postalCode, String countryCode) {
    public Address {
        Objects.requireNonNull(street);  Objects.requireNonNull(city);
        Objects.requireNonNull(postalCode); Objects.requireNonNull(countryCode);
        if (street.isBlank())      throw new IllegalArgumentException("street must not be blank");
        if (city.isBlank())        throw new IllegalArgumentException("city must not be blank");
        if (postalCode.isBlank())  throw new IllegalArgumentException("postalCode must not be blank");
        if (countryCode.length() != 2) throw new IllegalArgumentException("countryCode must be 2-letter ISO code");
        countryCode = countryCode.toUpperCase();
    }
    public boolean isDomestic() { return "PL".equals(countryCode); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/valueobject/PhoneNumber.java" << 'JAVA'
package com.example.order.domain.customer.valueobject;

import java.util.Objects;
import java.util.regex.Pattern;

public final class PhoneNumber {
    private static final Pattern E164 = Pattern.compile("^\\+[1-9]\\d{6,14}$");
    private final String value;
    private PhoneNumber(String v) { Objects.requireNonNull(v); String n = v.replaceAll("\\s",""); if (!E164.matcher(n).matches()) throw new IllegalArgumentException("Invalid E.164 phone: " + v); value = n; }
    public static PhoneNumber of(String v) { return new PhoneNumber(v); }
    public String getValue()               { return value; }
    @Override public boolean equals(Object o) { return o instanceof PhoneNumber p && value.equals(p.value); }
    @Override public int    hashCode()        { return Objects.hash(value); }
    @Override public String toString()        { return value; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/aggregate/Customer.java" << 'JAVA'
package com.example.order.domain.customer.aggregate;

import com.example.order.domain.customer.event.*;
import com.example.order.domain.customer.exception.CustomerBlockedException;
import com.example.order.domain.customer.valueobject.*;
import com.example.order.shared.aggregate.AggregateRoot;
import java.time.Instant;
import java.util.Objects;

public class Customer extends AggregateRoot {
    private final CustomerId id;
    private String firstName, lastName;
    private Email email;
    private PhoneNumber phoneNumber;
    private Address defaultAddress;
    private CustomerStatus status;
    private final Instant registeredAt;
    private Instant updatedAt;
    private String blockReason;

    private Customer(CustomerId id, String firstName, String lastName, Email email, PhoneNumber phoneNumber, Address defaultAddress) {
        this.id = Objects.requireNonNull(id); this.firstName = Objects.requireNonNull(firstName); this.lastName = Objects.requireNonNull(lastName);
        this.email = Objects.requireNonNull(email); this.phoneNumber = phoneNumber; this.defaultAddress = Objects.requireNonNull(defaultAddress);
        this.status = CustomerStatus.PENDING_VERIFICATION; this.registeredAt = Instant.now(); this.updatedAt = registeredAt;
    }

    public static Customer register(CustomerId id, String firstName, String lastName, Email email, PhoneNumber phoneNumber, Address defaultAddress) {
        Customer c = new Customer(id, firstName, lastName, email, phoneNumber, defaultAddress);
        c.registerEvent(new CustomerRegistered(id.asString(), firstName, lastName, email.getValue()));
        return c;
    }

    public void activate()          { if (status != CustomerStatus.PENDING_VERIFICATION) throw new IllegalStateException("Only PENDING customers can be activated"); status = CustomerStatus.ACTIVE; touch(); }
    public void block(String reason){ if (status != CustomerStatus.ACTIVE) throw new IllegalStateException("Only ACTIVE customers can be blocked"); status = CustomerStatus.BLOCKED; blockReason = reason; touch(); registerEvent(new CustomerBlocked(id.asString(), reason)); }
    public void unblock()           { if (status != CustomerStatus.BLOCKED) throw new IllegalStateException("Only BLOCKED customers can be unblocked"); status = CustomerStatus.ACTIVE; blockReason = null; touch(); }
    public void changeAddress(Address a) { Objects.requireNonNull(a); Address prev = defaultAddress; defaultAddress = a; touch(); registerEvent(new AddressChanged(id.asString(), prev, a)); }
    public void assertEligibleForOrders() { if (!status.isEligibleForOrders()) throw new CustomerBlockedException(id, status); }

    public CustomerId     getId()              { return id; }
    public String         getFirstName()       { return firstName; }
    public String         getLastName()        { return lastName; }
    public Email          getEmail()           { return email; }
    public PhoneNumber    getPhoneNumber()     { return phoneNumber; }
    public Address        getDefaultAddress()  { return defaultAddress; }
    public CustomerStatus getStatus()          { return status; }
    public Instant        getRegisteredAt()    { return registeredAt; }
    public Instant        getUpdatedAt()       { return updatedAt; }
    public String         getBlockReason()     { return blockReason; }
    public String         getFullName()        { return firstName + " " + lastName; }
    private void touch()                       { updatedAt = Instant.now(); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/event/CustomerRegistered.java" << 'JAVA'
package com.example.order.domain.customer.event;

import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;

@DomainEventVersion(1)
public final class CustomerRegistered extends DomainEventBase {
    private final String firstName, lastName, email;
    public CustomerRegistered(String customerId, String firstName, String lastName, String email) {
        super(customerId, "Customer", 1); this.firstName = firstName; this.lastName = lastName; this.email = email;
    }
    public String getFirstName() { return firstName; }
    public String getLastName()  { return lastName; }
    public String getEmail()     { return email; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/event/CustomerBlocked.java" << 'JAVA'
package com.example.order.domain.customer.event;

import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;

@DomainEventVersion(1)
public final class CustomerBlocked extends DomainEventBase {
    private final String reason;
    public CustomerBlocked(String customerId, String reason) { super(customerId, "Customer", 1); this.reason = reason; }
    public String getReason() { return reason; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/event/AddressChanged.java" << 'JAVA'
package com.example.order.domain.customer.event;

import com.example.order.domain.customer.valueobject.Address;
import com.example.order.shared.event.DomainEventBase;
import com.example.order.shared.event.DomainEventVersion;

@DomainEventVersion(1)
public final class AddressChanged extends DomainEventBase {
    private final Address previousAddress, newAddress;
    public AddressChanged(String customerId, Address previousAddress, Address newAddress) {
        super(customerId, "Customer", 1); this.previousAddress = previousAddress; this.newAddress = newAddress;
    }
    public Address getPreviousAddress() { return previousAddress; }
    public Address getNewAddress()      { return newAddress; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/specification/CustomerEligibleForOrderSpec.java" << 'JAVA'
package com.example.order.domain.customer.specification;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.shared.specification.CompositeSpecification;

public final class CustomerEligibleForOrderSpec extends CompositeSpecification<Customer> {
    @Override public boolean isSatisfiedBy(Customer c) { return c.getStatus().isEligibleForOrders(); }
    @Override public String describeViolation(Customer c) { return "Customer " + c.getId() + " not eligible. Status: " + c.getStatus(); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/specification/CustomerBlockedSpec.java" << 'JAVA'
package com.example.order.domain.customer.specification;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.valueobject.CustomerStatus;
import com.example.order.domain.shared.specification.CompositeSpecification;

public final class CustomerBlockedSpec extends CompositeSpecification<Customer> {
    @Override public boolean isSatisfiedBy(Customer c) { return c.getStatus() == CustomerStatus.BLOCKED; }
    @Override public String describeViolation(Customer c) { return "Customer " + c.getId() + " is not blocked (status: " + c.getStatus() + ")"; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/policy/CustomerEligibilityPolicy.java" << 'JAVA'
package com.example.order.domain.customer.policy;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.exception.CustomerBlockedException;
import com.example.order.domain.customer.specification.CustomerEligibleForOrderSpec;

public final class CustomerEligibilityPolicy {
    private final CustomerEligibleForOrderSpec spec = new CustomerEligibleForOrderSpec();
    public void assertEligible(Customer c) { if (spec.isNotSatisfiedBy(c)) throw new CustomerBlockedException(c.getId(), c.getStatus()); }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/factory/CustomerFactory.java" << 'JAVA'
package com.example.order.domain.customer.factory;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.valueobject.*;

public final class CustomerFactory {
    public Customer register(String firstName, String lastName, String email, String phoneNumber,
                              String street, String city, String postalCode, String countryCode) {
        return Customer.register(CustomerId.generate(), firstName, lastName, Email.of(email),
                phoneNumber != null ? PhoneNumber.of(phoneNumber) : null,
                new Address(street, city, postalCode, countryCode));
    }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/repository/CustomerDomainRepository.java" << 'JAVA'
package com.example.order.domain.customer.repository;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.customer.valueobject.Email;
import java.util.Optional;

public interface CustomerDomainRepository {
    void save(Customer customer);
    Optional<Customer> findById(CustomerId id);
    Customer findByIdOrThrow(CustomerId id);
    Optional<Customer> findByEmail(Email email);
    boolean exists(CustomerId id);
    boolean existsByEmail(Email email);
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/service/CustomerValidationDomainService.java" << 'JAVA'
package com.example.order.domain.customer.service;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.repository.CustomerDomainRepository;
import com.example.order.domain.customer.valueobject.CustomerId;

public class CustomerValidationDomainService {
    private final CustomerDomainRepository repo;
    public CustomerValidationDomainService(CustomerDomainRepository repo) { this.repo = repo; }
    public Customer loadAndAssertEligible(CustomerId id) { Customer c = repo.findByIdOrThrow(id); c.assertEligibleForOrders(); return c; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/exception/CustomerNotFoundException.java" << 'JAVA'
package com.example.order.domain.customer.exception;

import com.example.order.domain.customer.valueobject.CustomerId;

public final class CustomerNotFoundException extends RuntimeException {
    private final CustomerId customerId;
    public CustomerNotFoundException(CustomerId id) { super("Customer not found: " + id); this.customerId = id; }
    public CustomerId getCustomerId() { return customerId; }
}
JAVA

write_file "order-domain/src/main/java/com/example/order/domain/customer/exception/CustomerBlockedException.java" << 'JAVA'
package com.example.order.domain.customer.exception;

import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.customer.valueobject.CustomerStatus;

public final class CustomerBlockedException extends RuntimeException {
    private final CustomerId customerId;
    private final CustomerStatus currentStatus;
    public CustomerBlockedException(CustomerId id, CustomerStatus status) {
        super("Customer %s not eligible. Status: %s".formatted(id, status));
        this.customerId = id; this.currentStatus = status;
    }
    public CustomerId    getCustomerId()    { return customerId; }
    public CustomerStatus getCurrentStatus(){ return currentStatus; }
}
JAVA

# ── Domain unit tests ─────────────────────────────────────────────────────────

write_file "order-domain/src/test/java/com/example/order/domain/order/OrderTest.java" << 'JAVA'
package com.example.order.domain.order;

import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.event.OrderPlaced;
import com.example.order.domain.order.exception.InvalidOrderStateException;
import com.example.order.domain.order.valueobject.*;
import com.example.order.domain.shared.valueobject.Money;
import org.junit.jupiter.api.*;
import java.math.BigDecimal;
import java.util.UUID;
import static org.assertj.core.api.Assertions.*;

@DisplayName("Order Aggregate")
class OrderTest {
    private Order order;
    private final ProductId productId = ProductId.of(UUID.randomUUID());
    private final SKU sku = SKU.of("SHIRT-BLUE-M");
    private final Money price = Money.of("49.99", "PLN");

    @BeforeEach void setUp() { order = Order.createDraft(OrderId.generate(), CustomerId.generate()); }

    @Test @DisplayName("addLine should add a line and raise OrderLineAdded event")
    void addLine_shouldAddLineAndRaiseEvent() {
        order.addLine(productId, sku, Quantity.of(2), price);
        assertThat(order.getLines()).hasSize(1);
        assertThat(order.getDomainEvents()).hasSize(1);
    }

    @Test @DisplayName("place should fail with no lines")
    void place_shouldFailWhenNoLines() {
        assertThatThrownBy(() -> order.place()).isInstanceOf(InvalidOrderStateException.class);
    }

    @Test @DisplayName("place should transition to PLACED and raise OrderPlaced")
    void place_shouldTransitionAndRaiseEvent() {
        order.addLine(productId, sku, Quantity.of(1), price);
        order.place();
        assertThat(order.getStatus()).isEqualTo(OrderStatus.PLACED);
        assertThat(order.getDomainEvents()).filteredOn(e -> e instanceof OrderPlaced).hasSize(1);
    }

    @Test @DisplayName("cancel should fail on SHIPPED order")
    void cancel_shouldFailWhenShipped() {
        order.addLine(productId, sku, Quantity.of(1), price);
        order.place(); order.confirm(); order.ship();
        assertThatThrownBy(() -> order.cancel("late")).isInstanceOf(InvalidOrderStateException.class);
    }

    @Test @DisplayName("calculateTotal should subtract discount")
    void calculateTotal_shouldSubtractDiscount() {
        order.addLine(productId, sku, Quantity.of(1), Money.of("100.00","PLN"));
        order.place();
        order.applyDiscount(Money.of("10.00","PLN"));
        assertThat(order.calculateTotal().getAmount()).isEqualByComparingTo(new BigDecimal("90.00"));
    }

    @Test @DisplayName("clearDomainEvents should empty event list")
    void clearDomainEvents_shouldEmptyEventList() {
        order.addLine(productId, sku, Quantity.of(1), price); order.place();
        assertThat(order.getDomainEvents()).isNotEmpty();
        order.clearDomainEvents();
        assertThat(order.getDomainEvents()).isEmpty();
    }
}
JAVA

write_file "order-domain/src/test/java/com/example/order/domain/order/OrderLineTest.java" << 'JAVA'
package com.example.order.domain.order;

import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.aggregate.OrderLine;
import com.example.order.domain.order.valueobject.*;
import com.example.order.domain.shared.valueobject.Money;
import org.junit.jupiter.api.*;
import java.math.BigDecimal;
import java.util.UUID;
import static org.assertj.core.api.Assertions.*;

@DisplayName("OrderLine")
class OrderLineTest {
    @Test @DisplayName("getLineTotal = unitPrice × quantity")
    void getLineTotal_shouldMultiply() {
        Order order = Order.createDraft(OrderId.generate(), CustomerId.generate());
        order.addLine(ProductId.of(UUID.randomUUID()), SKU.of("WATCH-GOLD"), Quantity.of(3), Money.of("150.00","PLN"));
        assertThat(order.getLines().get(0).getLineTotal().getAmount()).isEqualByComparingTo(new BigDecimal("450.00"));
    }

    @Test @DisplayName("removeLine reduces line count")
    void removeLine_reducesCount() {
        Order order = Order.createDraft(OrderId.generate(), CustomerId.generate());
        order.addLine(ProductId.of(UUID.randomUUID()), SKU.of("ITEM-ONE"), Quantity.of(1), Money.of("10.00","PLN"));
        order.addLine(ProductId.of(UUID.randomUUID()), SKU.of("ITEM-TWO"), Quantity.of(2), Money.of("20.00","PLN"));
        UUID lineId = order.getLines().get(0).getLineId();
        order.removeLine(lineId);
        assertThat(order.getLines()).hasSize(1);
    }
}
JAVA

write_file "order-domain/src/test/java/com/example/order/domain/order/OrderPricingDomainServiceTest.java" << 'JAVA'
package com.example.order.domain.order;

import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.policy.BulkOrderDiscountPolicy;
import com.example.order.domain.order.service.OrderPricingDomainService;
import com.example.order.domain.order.valueobject.*;
import com.example.order.domain.shared.valueobject.Money;
import org.junit.jupiter.api.*;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import static org.assertj.core.api.Assertions.*;

@DisplayName("OrderPricingDomainService")
class OrderPricingDomainServiceTest {
    private Order order;
    private final ProductId pid = ProductId.of(UUID.randomUUID());

    @BeforeEach void setUp() { order = Order.createDraft(OrderId.generate(), CustomerId.generate()); }

    @Test @DisplayName("applies 10% bulk discount at threshold")
    void shouldApplyBulkDiscount() {
        order.addLine(pid, SKU.of("BULK-ITEM"), Quantity.of(50), Money.of("2.00","PLN")); order.place();
        Money net = new OrderPricingDomainService(List.of(new BulkOrderDiscountPolicy())).computeAndApplyDiscount(order);
        assertThat(net.getAmount()).isEqualByComparingTo(new BigDecimal("90.00"));
    }

    @Test @DisplayName("no discount below threshold")
    void shouldNotApplyBelowThreshold() {
        order.addLine(pid, SKU.of("FEW-ITEMS"), Quantity.of(5), Money.of("10.00","PLN")); order.place();
        Money net = new OrderPricingDomainService(List.of(new BulkOrderDiscountPolicy())).computeAndApplyDiscount(order);
        assertThat(net.getAmount()).isEqualByComparingTo(new BigDecimal("50.00"));
    }
}
JAVA

write_file "order-domain/src/test/java/com/example/order/domain/customer/CustomerTest.java" << 'JAVA'
package com.example.order.domain.customer;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.event.CustomerRegistered;
import com.example.order.domain.customer.exception.CustomerBlockedException;
import com.example.order.domain.customer.valueobject.*;
import org.junit.jupiter.api.*;
import static org.assertj.core.api.Assertions.*;

@DisplayName("Customer Aggregate")
class CustomerTest {
    private Customer customer;

    @BeforeEach void setUp() {
        customer = Customer.register(CustomerId.generate(), "Jane", "Doe",
                Email.of("jane.doe@example.com"), PhoneNumber.of("+48123456789"),
                new Address("ul. Kwiatowa 1", "Warsaw", "00-001", "PL"));
    }

    @Test void register_shouldStartPending()      { assertThat(customer.getStatus()).isEqualTo(CustomerStatus.PENDING_VERIFICATION); }
    @Test void register_shouldRaiseEvent()        { assertThat(customer.getDomainEvents()).hasSize(1).first().isInstanceOf(CustomerRegistered.class); }

    @Test void block_shouldBlockAndRaiseEvent()   { customer.activate(); customer.block("Fraud"); assertThat(customer.getStatus()).isEqualTo(CustomerStatus.BLOCKED); }
    @Test void block_shouldThrowWhenNotActive()   { assertThatThrownBy(() -> customer.block("x")).isInstanceOf(IllegalStateException.class); }
    @Test void unblock_shouldRestoreActive()      { customer.activate(); customer.block("x"); customer.unblock(); assertThat(customer.getStatus()).isEqualTo(CustomerStatus.ACTIVE); }
    @Test void assertEligible_throwsWhenBlocked() { customer.activate(); customer.block("x"); assertThatThrownBy(() -> customer.assertEligibleForOrders()).isInstanceOf(CustomerBlockedException.class); }
}
JAVA

echo "  ✓ Part 1 complete (shared-kernel + domain)"
