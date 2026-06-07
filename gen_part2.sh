#!/usr/bin/env bash
# =============================================================================
#  gen_part2.sh — Application Layer
# =============================================================================
set -euo pipefail

if [ -z "${TARGET:-}" ]; then
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  TARGET="${ROOT}/order-service"
  write_file() { local p="$1"; local f="$TARGET/$p"; mkdir -p "$(dirname "$f")"; cat > "$f"; }
fi

# ══════════════════════════════════════════════════════════════════════════════
#  SHARED application contracts
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-application/src/main/java/com/example/order/application/shared/usecase/CommandHandler.java" << 'JAVA'
package com.example.order.application.shared.usecase;

@FunctionalInterface
public interface CommandHandler<C, R> {
    R handle(C command);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/usecase/QueryHandler.java" << 'JAVA'
package com.example.order.application.shared.usecase;

@FunctionalInterface
public interface QueryHandler<Q, R> {
    R handle(Q query);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/CommandBus.java" << 'JAVA'
package com.example.order.application.shared.bus;

public interface CommandBus {
    <C, R> R dispatch(C command);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/AsyncCommandBus.java" << 'JAVA'
package com.example.order.application.shared.bus;

import java.util.concurrent.CompletableFuture;

public interface AsyncCommandBus {
    <C, R> CompletableFuture<R> dispatchAsync(C command);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/QueryBus.java" << 'JAVA'
package com.example.order.application.shared.bus;

public interface QueryBus {
    <Q, R> R dispatch(Q query);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/middleware/CommandHandlerMiddleware.java" << 'JAVA'
package com.example.order.application.shared.bus.middleware;

import java.util.function.Supplier;

public interface CommandHandlerMiddleware {
    <C, R> R handle(C command, Supplier<R> next);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/middleware/ValidationMiddleware.java" << 'JAVA'
package com.example.order.application.shared.bus.middleware;

import jakarta.validation.ConstraintViolation;
import jakarta.validation.ConstraintViolationException;
import jakarta.validation.Validator;
import java.util.Set;
import java.util.function.Supplier;

public class ValidationMiddleware implements CommandHandlerMiddleware {
    private final Validator validator;
    public ValidationMiddleware(Validator validator) { this.validator = validator; }

    @Override
    public <C, R> R handle(C command, Supplier<R> next) {
        Set<ConstraintViolation<C>> violations = validator.validate(command);
        if (!violations.isEmpty()) throw new ConstraintViolationException("Command validation failed: " + command.getClass().getSimpleName(), violations);
        return next.get();
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/middleware/IdempotencyMiddleware.java" << 'JAVA'
package com.example.order.application.shared.bus.middleware;

import com.example.order.application.shared.port.outbound.IdempotencyStore;
import com.example.order.shared.valueobject.IdempotencyKey;
import java.util.Optional;
import java.util.function.Supplier;

public class IdempotencyMiddleware implements CommandHandlerMiddleware {
    private final IdempotencyStore store;
    public IdempotencyMiddleware(IdempotencyStore store) { this.store = store; }

    @Override @SuppressWarnings("unchecked")
    public <C, R> R handle(C command, Supplier<R> next) {
        if (!(command instanceof IdempotentCommand ic)) return next.get();
        Optional<Object> cached = store.find(ic.getIdempotencyKey());
        if (cached.isPresent()) return (R) cached.get();
        R result = next.get();
        store.store(ic.getIdempotencyKey(), result);
        return result;
    }

    public interface IdempotentCommand {
        IdempotencyKey getIdempotencyKey();
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/middleware/TracingMiddleware.java" << 'JAVA'
package com.example.order.application.shared.bus.middleware;

import com.example.order.application.shared.port.outbound.TracingPort;
import java.util.function.Supplier;

public class TracingMiddleware implements CommandHandlerMiddleware {
    private final TracingPort tracing;
    public TracingMiddleware(TracingPort tracing) { this.tracing = tracing; }

    @Override
    public <C, R> R handle(C command, Supplier<R> next) {
        return tracing.withSpan("command." + command.getClass().getSimpleName(), next::get);
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/bus/middleware/MetricsMiddleware.java" << 'JAVA'
package com.example.order.application.shared.bus.middleware;

import com.example.order.application.shared.port.outbound.MetricsPort;
import java.util.function.Supplier;

public class MetricsMiddleware implements CommandHandlerMiddleware {
    private final MetricsPort metrics;
    public MetricsMiddleware(MetricsPort metrics) { this.metrics = metrics; }

    @Override
    public <C, R> R handle(C command, Supplier<R> next) {
        String name = command.getClass().getSimpleName();
        long start = System.currentTimeMillis();
        try {
            R r = next.get();
            metrics.recordCommandSuccess(name, System.currentTimeMillis() - start);
            return r;
        } catch (Exception e) {
            metrics.recordCommandFailure(name, e.getClass().getSimpleName());
            throw e;
        }
    }
}
JAVA

# ── Shared outbound ports ─────────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/OrderEventPublisher.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import com.example.order.domain.shared.event.DomainEvent;

public interface OrderEventPublisher {
    void publish(DomainEvent event);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/PaymentPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import java.math.BigDecimal;
import java.util.UUID;

public interface PaymentPort {
    String authorise(UUID orderId, UUID customerId, BigDecimal amount, String currency);
    void   capture(String authorisationId);
    void   void_(String authorisationId);
    void   refund(UUID orderId, BigDecimal amount, String currency);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/IdempotencyStore.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import com.example.order.shared.valueobject.IdempotencyKey;
import java.util.Optional;

public interface IdempotencyStore {
    Optional<Object> find(IdempotencyKey key);
    void store(IdempotencyKey key, Object result);
    void invalidate(IdempotencyKey key);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/TracingPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import java.util.concurrent.Callable;

public interface TracingPort {
    <R> R withSpan(String spanName, Callable<R> action);
    void tag(String key, String value);
    void recordException(Throwable throwable);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/MetricsPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

public interface MetricsPort {
    void recordCommandSuccess(String commandName, long durationMs);
    void recordCommandFailure(String commandName, String errorType);
    void incrementCounter(String metricName, String... tags);
    void recordGauge(String metricName, double value, String... tags);
    void recordHistogram(String metricName, long value, String... tags);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/AuditPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import java.util.UUID;

public interface AuditPort {
    void record(UUID actorId, String resourceType, String resourceId, String action, String outcome, String details);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/FeatureFlagPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

public interface FeatureFlagPort {
    String FLAG_BULK_ORDER_DISCOUNT   = "order.bulk-discount.enabled";
    String FLAG_ASYNC_SAGA            = "order.async-saga.enabled";
    String FLAG_EVENT_SOURCING_REPLAY = "order.event-sourcing-replay.enabled";
    boolean isEnabled(String flagName);
    boolean isEnabledForUser(String flagName, String userId);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/DistributedLockPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import java.time.Duration;
import java.util.Optional;
import java.util.concurrent.Callable;

public interface DistributedLockPort {
    <R> Optional<R> withLock(String lockKey, Duration ttl, Callable<R> action);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/RateLimitPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

public interface RateLimitPort {
    boolean tryConsume(String bucketKey);
    long remainingTokens(String bucketKey);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/StructuredLogPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import java.util.Map;

public interface StructuredLogPort {
    void info(String message, Map<String, Object> context);
    void warn(String message, Map<String, Object> context);
    void error(String message, Throwable cause, Map<String, Object> context);
    void debug(String message, Map<String, Object> context);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/EventReplayPort.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import java.time.Instant;

public interface EventReplayPort {
    void replayFrom(String aggregateType, Instant fromInstant, int batchSize);
    void replayAggregate(String aggregateId, long fromVersion);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/port/outbound/CustomerEventPublisher.java" << 'JAVA'
package com.example.order.application.shared.port.outbound;

import com.example.order.domain.shared.event.DomainEvent;

public interface CustomerEventPublisher {
    void publish(DomainEvent event);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/exception/ApplicationException.java" << 'JAVA'
package com.example.order.application.shared.exception;

public class ApplicationException extends RuntimeException {
    private final String errorCode;
    public ApplicationException(String errorCode, String message)                  { super(message); this.errorCode = errorCode; }
    public ApplicationException(String errorCode, String message, Throwable cause) { super(message, cause); this.errorCode = errorCode; }
    public String getErrorCode() { return errorCode; }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/exception/UseCaseValidationException.java" << 'JAVA'
package com.example.order.application.shared.exception;

import java.util.List;

public final class UseCaseValidationException extends ApplicationException {
    private final List<String> violations;
    public UseCaseValidationException(List<String> violations) { super("VALIDATION_FAILED", "Use-case validation failed: " + String.join("; ", violations)); this.violations = List.copyOf(violations); }
    public UseCaseValidationException(String violation)        { this(List.of(violation)); }
    public List<String> getViolations()                        { return violations; }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/acl/OrderCustomerACL.java" << 'JAVA'
package com.example.order.application.shared.acl;

import com.example.order.domain.customer.valueobject.CustomerId;

public interface OrderCustomerACL {
    String getCustomerFullName(CustomerId customerId);
    String getCustomerDefaultAddress(CustomerId customerId);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/saga/SagaRepository.java" << 'JAVA'
package com.example.order.application.shared.saga;

public interface SagaRepository<S> {
    void save(String sagaId, S state);
    S    load(String sagaId, Class<S> stateClass);
    void delete(String sagaId);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/shared/idempotency/IdempotencyTTLPolicy.java" << 'JAVA'
package com.example.order.application.shared.idempotency;

import java.time.Duration;

public final class IdempotencyTTLPolicy {
    public static final Duration DEFAULT_TTL = Duration.ofHours(48);
    public static final Duration SHORT_TTL   = Duration.ofHours(6);
    public static final Duration LONG_TTL    = Duration.ofDays(7);
    private IdempotencyTTLPolicy() {}
    public static Duration forCommand(String commandClassName) {
        return switch (commandClassName) {
            case "RegisterCustomerCommand" -> LONG_TTL;
            case "PlaceOrderCommand", "CancelOrderCommand" -> DEFAULT_TTL;
            default -> DEFAULT_TTL;
        };
    }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  ORDER application — ports
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-application/src/main/java/com/example/order/application/order/port/outbound/OrderRepository.java" << 'JAVA'
package com.example.order.application.order.port.outbound;

import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.valueobject.OrderId;
import java.util.Optional;

public interface OrderRepository {
    void save(Order order);
    Optional<Order> findById(OrderId id);
    Order findByIdOrThrow(OrderId id);
    boolean exists(OrderId id);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/port/outbound/OrderQueryRepository.java" << 'JAVA'
package com.example.order.application.order.port.outbound;

import com.example.order.application.order.readmodel.OrderSummaryView;
import com.example.order.application.order.readmodel.OrderView;
import com.example.order.domain.order.valueobject.OrderId;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface OrderQueryRepository {
    Optional<OrderView> findOrderView(OrderId orderId);
    List<OrderSummaryView> findOrderSummaries(UUID customerId, String statusFilter, int page, int size);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/port/outbound/OrderEventStore.java" << 'JAVA'
package com.example.order.application.order.port.outbound;

import com.example.order.domain.shared.event.DomainEvent;
import java.util.List;

public interface OrderEventStore {
    void appendEvents(String aggregateId, List<DomainEvent> events, long expectedVersion);
    List<DomainEvent> loadEvents(String aggregateId);
    List<DomainEvent> loadEventsFrom(String aggregateId, long fromVersion);
    long getCurrentVersion(String aggregateId);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/port/outbound/OrderSnapshotPort.java" << 'JAVA'
package com.example.order.application.order.port.outbound;

import com.example.order.domain.order.aggregate.Order;
import java.util.Optional;

public interface OrderSnapshotPort {
    void saveSnapshot(Order order);
    Optional<Order> loadLatestSnapshot(String orderId);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/port/outbound/InventoryPort.java" << 'JAVA'
package com.example.order.application.order.port.outbound;

import java.util.UUID;

public interface InventoryPort {
    void reserve(UUID orderId, UUID productId, int quantity);
    void release(UUID orderId, UUID productId, int quantity);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/port/outbound/InventoryReadPort.java" << 'JAVA'
package com.example.order.application.order.port.outbound;

import java.util.UUID;

public interface InventoryReadPort {
    boolean isAvailable(UUID productId, int quantity);
    int getAvailableQuantity(UUID productId);
}
JAVA

# ── Read models ───────────────────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/order/readmodel/OrderView.java" << 'JAVA'
package com.example.order.application.order.readmodel;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

public record OrderView(UUID orderId, UUID customerId, String customerFullName, String status,
        BigDecimal grossTotal, BigDecimal discount, BigDecimal netTotal, String currency,
        Instant createdAt, Instant updatedAt, String cancellationReason, List<OrderLineView> lines) {
    public record OrderLineView(UUID lineId, UUID productId, String sku, int quantity,
            BigDecimal unitPrice, BigDecimal lineTotal, String currency) {}
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/readmodel/OrderSummaryView.java" << 'JAVA'
package com.example.order.application.order.readmodel;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

public record OrderSummaryView(UUID orderId, UUID customerId, String status,
        int lineCount, BigDecimal netTotal, String currency, Instant createdAt) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/readmodel/OrderTimelineView.java" << 'JAVA'
package com.example.order.application.order.readmodel;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

public record OrderTimelineView(UUID orderId, List<TimelineEntry> entries) {
    public record TimelineEntry(UUID eventId, String eventType, Instant occurredOn, String description) {}
}
JAVA

# ── Order command use cases ───────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/order/usecase/command/PlaceOrderCommand.java" << 'JAVA'
package com.example.order.application.order.usecase.command;

import com.example.order.application.shared.bus.middleware.IdempotencyMiddleware;
import com.example.order.shared.valueobject.IdempotencyKey;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

public record PlaceOrderCommand(
        @NotNull UUID customerId,
        @NotEmpty @Valid List<OrderLineDto> lines,
        @NotNull IdempotencyKey idempotencyKey
) implements IdempotencyMiddleware.IdempotentCommand {
    @Override public IdempotencyKey getIdempotencyKey() { return idempotencyKey; }
    public record OrderLineDto(@NotNull UUID productId, @NotNull String sku,
            @Min(1) int quantity, @NotNull BigDecimal unitPrice, @NotBlank String currency) {}
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/command/PlaceOrderHandler.java" << 'JAVA'
package com.example.order.application.order.usecase.command;

import com.example.order.application.order.port.outbound.*;
import com.example.order.application.shared.acl.OrderCustomerACL;
import com.example.order.application.shared.usecase.CommandHandler;
import com.example.order.domain.customer.service.CustomerValidationDomainService;
import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.factory.OrderFactory;
import com.example.order.domain.order.service.OrderPricingDomainService;
import com.example.order.domain.order.valueobject.*;
import com.example.order.domain.shared.event.DomainEventPublisher;
import com.example.order.domain.shared.valueobject.Money;
import java.util.Currency;
import java.util.UUID;

public class PlaceOrderHandler implements CommandHandler<PlaceOrderCommand, UUID> {
    private final OrderFactory orderFactory;
    private final OrderRepository orderRepository;
    private final OrderEventStore orderEventStore;
    private final CustomerValidationDomainService customerValidation;
    private final OrderPricingDomainService pricingService;
    private final DomainEventPublisher eventPublisher;
    private final OrderCustomerACL orderCustomerACL;

    public PlaceOrderHandler(OrderFactory orderFactory, OrderRepository orderRepository, OrderEventStore orderEventStore,
            CustomerValidationDomainService customerValidation, OrderPricingDomainService pricingService,
            DomainEventPublisher eventPublisher, OrderCustomerACL orderCustomerACL) {
        this.orderFactory = orderFactory; this.orderRepository = orderRepository; this.orderEventStore = orderEventStore;
        this.customerValidation = customerValidation; this.pricingService = pricingService;
        this.eventPublisher = eventPublisher; this.orderCustomerACL = orderCustomerACL;
    }

    @Override
    public UUID handle(PlaceOrderCommand command) {
        customerValidation.loadAndAssertEligible(CustomerId.of(command.customerId()));
        Order order = orderFactory.createDraft(CustomerId.of(command.customerId()));
        for (var dto : command.lines()) {
            order.addLine(ProductId.of(dto.productId()), SKU.of(dto.sku()),
                    Quantity.of(dto.quantity()), Money.of(dto.unitPrice(), Currency.getInstance(dto.currency())));
        }
        pricingService.computeAndApplyDiscount(order);
        order.place();
        orderRepository.save(order);
        eventPublisher.publishAll(order.getDomainEvents());
        order.clearDomainEvents();
        return order.getId().getValue();
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/command/CancelOrderCommand.java" << 'JAVA'
package com.example.order.application.order.usecase.command;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import java.util.UUID;

public record CancelOrderCommand(@NotNull UUID orderId, @NotBlank String reason, @NotNull UUID requestingUserId) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/command/CancelOrderHandler.java" << 'JAVA'
package com.example.order.application.order.usecase.command;

import com.example.order.application.order.port.outbound.OrderRepository;
import com.example.order.application.shared.usecase.CommandHandler;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.exception.InvalidOrderStateException;
import com.example.order.domain.order.specification.OrderCancellableSpec;
import com.example.order.domain.order.valueobject.OrderId;
import com.example.order.domain.shared.event.DomainEventPublisher;

public class CancelOrderHandler implements CommandHandler<CancelOrderCommand, Void> {
    private final OrderRepository orderRepository;
    private final DomainEventPublisher eventPublisher;
    private final OrderCancellableSpec spec = new OrderCancellableSpec();

    public CancelOrderHandler(OrderRepository orderRepository, DomainEventPublisher eventPublisher) {
        this.orderRepository = orderRepository; this.eventPublisher = eventPublisher;
    }

    @Override
    public Void handle(CancelOrderCommand command) {
        Order order = orderRepository.findByIdOrThrow(OrderId.of(command.orderId()));
        if (spec.isNotSatisfiedBy(order)) throw new InvalidOrderStateException(spec.describeViolation(order));
        order.cancel(command.reason());
        orderRepository.save(order);
        eventPublisher.publishAll(order.getDomainEvents());
        order.clearDomainEvents();
        return null;
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/command/ShipOrderCommand.java" << 'JAVA'
package com.example.order.application.order.usecase.command;

import jakarta.validation.constraints.NotNull;
import java.util.UUID;

public record ShipOrderCommand(@NotNull UUID orderId) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/command/ShipOrderHandler.java" << 'JAVA'
package com.example.order.application.order.usecase.command;

import com.example.order.application.order.port.outbound.OrderRepository;
import com.example.order.application.shared.usecase.CommandHandler;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.exception.InvalidOrderStateException;
import com.example.order.domain.order.specification.OrderEligibleForShipmentSpec;
import com.example.order.domain.order.valueobject.OrderId;
import com.example.order.domain.shared.event.DomainEventPublisher;

public class ShipOrderHandler implements CommandHandler<ShipOrderCommand, Void> {
    private final OrderRepository orderRepository;
    private final DomainEventPublisher eventPublisher;
    private final OrderEligibleForShipmentSpec spec = new OrderEligibleForShipmentSpec();

    public ShipOrderHandler(OrderRepository orderRepository, DomainEventPublisher eventPublisher) {
        this.orderRepository = orderRepository; this.eventPublisher = eventPublisher;
    }

    @Override
    public Void handle(ShipOrderCommand command) {
        Order order = orderRepository.findByIdOrThrow(OrderId.of(command.orderId()));
        if (spec.isNotSatisfiedBy(order)) throw new InvalidOrderStateException(spec.describeViolation(order));
        order.ship();
        orderRepository.save(order);
        eventPublisher.publishAll(order.getDomainEvents());
        order.clearDomainEvents();
        return null;
    }
}
JAVA

# ── Order query use cases ─────────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/order/usecase/query/GetOrderQuery.java" << 'JAVA'
package com.example.order.application.order.usecase.query;

import jakarta.validation.constraints.NotNull;
import java.util.UUID;

public record GetOrderQuery(@NotNull UUID orderId) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/query/GetOrderHandler.java" << 'JAVA'
package com.example.order.application.order.usecase.query;

import com.example.order.application.order.port.outbound.OrderQueryRepository;
import com.example.order.application.order.readmodel.OrderView;
import com.example.order.application.shared.usecase.QueryHandler;
import com.example.order.domain.order.exception.OrderNotFoundException;
import com.example.order.domain.order.valueobject.OrderId;

public class GetOrderHandler implements QueryHandler<GetOrderQuery, OrderView> {
    private final OrderQueryRepository queryRepository;
    public GetOrderHandler(OrderQueryRepository queryRepository) { this.queryRepository = queryRepository; }

    @Override
    public OrderView handle(GetOrderQuery query) {
        return queryRepository.findOrderView(OrderId.of(query.orderId()))
                .orElseThrow(() -> new OrderNotFoundException(OrderId.of(query.orderId())));
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/query/GetOrderTimelineQuery.java" << 'JAVA'
package com.example.order.application.order.usecase.query;

import jakarta.validation.constraints.NotNull;
import java.util.UUID;

public record GetOrderTimelineQuery(@NotNull UUID orderId) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/query/GetOrderTimelineHandler.java" << 'JAVA'
package com.example.order.application.order.usecase.query;

import com.example.order.application.order.port.outbound.OrderEventStore;
import com.example.order.application.order.readmodel.OrderTimelineView;
import com.example.order.application.shared.usecase.QueryHandler;
import com.example.order.domain.order.exception.OrderNotFoundException;
import com.example.order.domain.order.valueobject.OrderId;
import com.example.order.domain.shared.event.DomainEvent;
import java.util.List;
import java.util.UUID;

public class GetOrderTimelineHandler implements QueryHandler<GetOrderTimelineQuery, OrderTimelineView> {
    private final OrderEventStore eventStore;
    public GetOrderTimelineHandler(OrderEventStore eventStore) { this.eventStore = eventStore; }

    @Override
    public OrderTimelineView handle(GetOrderTimelineQuery query) {
        OrderId id = OrderId.of(query.orderId());
        List<DomainEvent> events = eventStore.loadEvents(id.asString());
        if (events.isEmpty()) throw new OrderNotFoundException(id);
        List<OrderTimelineView.TimelineEntry> entries = events.stream()
                .map(e -> new OrderTimelineView.TimelineEntry(e.getEventId(), e.getEventType(), e.getOccurredOn(), "Event: " + e.getEventType()))
                .toList();
        return new OrderTimelineView(query.orderId(), entries);
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/query/ListOrdersQuery.java" << 'JAVA'
package com.example.order.application.order.usecase.query;

import jakarta.validation.constraints.*;
import java.util.UUID;

public record ListOrdersQuery(UUID customerId, String statusFilter,
        @NotNull @Min(0) int page, @NotNull @Min(1) @Max(100) int size) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/usecase/query/ListOrdersHandler.java" << 'JAVA'
package com.example.order.application.order.usecase.query;

import com.example.order.application.order.port.outbound.OrderQueryRepository;
import com.example.order.application.order.readmodel.OrderSummaryView;
import com.example.order.application.shared.usecase.QueryHandler;
import java.util.List;

public class ListOrdersHandler implements QueryHandler<ListOrdersQuery, List<OrderSummaryView>> {
    private final OrderQueryRepository queryRepository;
    public ListOrdersHandler(OrderQueryRepository queryRepository) { this.queryRepository = queryRepository; }

    @Override
    public List<OrderSummaryView> handle(ListOrdersQuery query) {
        return queryRepository.findOrderSummaries(query.customerId(), query.statusFilter(), query.page(), query.size());
    }
}
JAVA

# ── Projections ───────────────────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/order/projection/ProjectionCheckpointStore.java" << 'JAVA'
package com.example.order.application.order.projection;

import java.util.Optional;

public interface ProjectionCheckpointStore {
    Optional<String> getLastProcessedEventId(String projectionName);
    void advance(String projectionName, String eventId);
    void reset(String projectionName);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/projection/OrderProjectionUpdater.java" << 'JAVA'
package com.example.order.application.order.projection;

import com.example.order.application.order.readmodel.OrderView;
import com.example.order.domain.order.event.*;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

public class OrderProjectionUpdater {
    private static final Logger log = LoggerFactory.getLogger(OrderProjectionUpdater.class);
    private final OrderProjectionRepository projectionRepository;
    private final ProjectionCheckpointStore checkpointStore;

    public OrderProjectionUpdater(OrderProjectionRepository projectionRepository, ProjectionCheckpointStore checkpointStore) {
        this.projectionRepository = projectionRepository; this.checkpointStore = checkpointStore;
    }

    public void on(OrderPlaced event) {
        List<OrderView.OrderLineView> lineViews = event.getLines().stream()
                .map(l -> new OrderView.OrderLineView(UUID.fromString(l.lineId()), UUID.fromString(l.productId()),
                        l.sku(), l.quantity(), l.unitPrice().getAmount(),
                        l.unitPrice().getAmount().multiply(java.math.BigDecimal.valueOf(l.quantity())), l.unitPrice().getCurrencyCode()))
                .toList();
        OrderView view = new OrderView(UUID.fromString(event.getAggregateId()), UUID.fromString(event.getCustomerId()),
                null, "PLACED", event.getTotalAmount().getAmount(), java.math.BigDecimal.ZERO,
                event.getTotalAmount().getAmount(), event.getTotalAmount().getCurrencyCode(),
                event.getOccurredOn(), event.getOccurredOn(), null, lineViews);
        projectionRepository.upsert(view);
        checkpointStore.advance("order-projection", event.getEventId().toString());
    }

    public void on(OrderCancelled event) {
        projectionRepository.updateStatus(UUID.fromString(event.getAggregateId()), "CANCELLED", event.getReason(), event.getOccurredOn());
        checkpointStore.advance("order-projection", event.getEventId().toString());
    }

    public void on(OrderShipped event) {
        projectionRepository.updateStatus(UUID.fromString(event.getAggregateId()), "SHIPPED", null, event.getOccurredOn());
        checkpointStore.advance("order-projection", event.getEventId().toString());
    }

    public interface OrderProjectionRepository {
        void upsert(OrderView view);
        void updateStatus(UUID orderId, String status, String cancellationReason, Instant updatedAt);
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/projection/OrderProjectionRebuilder.java" << 'JAVA'
package com.example.order.application.order.projection;

import com.example.order.application.order.port.outbound.OrderEventStore;
import com.example.order.domain.order.event.*;
import com.example.order.domain.shared.event.DomainEvent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import java.util.List;

public class OrderProjectionRebuilder {
    private static final Logger log   = LoggerFactory.getLogger(OrderProjectionRebuilder.class);
    private static final int    BATCH = 500;
    private final OrderEventStore eventStore;
    private final OrderProjectionUpdater updater;
    private final ProjectionCheckpointStore checkpointStore;

    public OrderProjectionRebuilder(OrderEventStore eventStore, OrderProjectionUpdater updater, ProjectionCheckpointStore checkpointStore) {
        this.eventStore = eventStore; this.updater = updater; this.checkpointStore = checkpointStore;
    }

    public void rebuild() {
        log.warn("Starting full Order projection rebuild...");
        checkpointStore.reset("order-projection");
        List<DomainEvent> batch; long offset = 0;
        do {
            batch = eventStore.loadEventsFrom("*", offset);
            batch.forEach(this::apply);
            offset += batch.size();
        } while (batch.size() == BATCH);
        log.warn("Rebuild complete. Processed {} events.", offset);
    }

    private void apply(DomainEvent event) {
        switch (event) {
            case OrderPlaced    e -> updater.on(e);
            case OrderCancelled e -> updater.on(e);
            case OrderShipped   e -> updater.on(e);
            default -> {}
        }
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/projection/OrderTimelineProjectionUpdater.java" << 'JAVA'
package com.example.order.application.order.projection;

import com.example.order.application.order.readmodel.OrderTimelineView;
import com.example.order.domain.shared.event.DomainEvent;
import java.util.UUID;

public class OrderTimelineProjectionUpdater {
    private final TimelineRepository timelineRepository;
    private final ProjectionCheckpointStore checkpointStore;

    public OrderTimelineProjectionUpdater(TimelineRepository timelineRepository, ProjectionCheckpointStore checkpointStore) {
        this.timelineRepository = timelineRepository; this.checkpointStore = checkpointStore;
    }

    public void on(DomainEvent event) {
        timelineRepository.append(UUID.fromString(event.getAggregateId()),
                new OrderTimelineView.TimelineEntry(event.getEventId(), event.getEventType(), event.getOccurredOn(), "Event: " + event.getEventType()));
        checkpointStore.advance("order-timeline-projection", event.getEventId().toString());
    }

    public interface TimelineRepository {
        void append(UUID orderId, OrderTimelineView.TimelineEntry entry);
    }
}
JAVA

# ── Fulfillment Saga ──────────────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/order/saga/fulfillment/OrderFulfillmentSagaState.java" << 'JAVA'
package com.example.order.application.order.saga.fulfillment;

import java.util.UUID;

public class OrderFulfillmentSagaState {
    public enum SagaStatus { STARTED, INVENTORY_RESERVED, PAYMENT_AUTHORISED, CUSTOMER_NOTIFIED, COMPLETED, COMPENSATING, COMPENSATION_FAILED, COMPENSATED }
    private UUID sagaId, orderId, customerId;
    private boolean inventoryReserved = false, paymentAuthorised = false, customerNotified = false;
    private String paymentAuthorisationRef = null;
    private SagaStatus status = SagaStatus.STARTED;
    private String failureReason;
    private int compensationAttempts = 0;

    public OrderFulfillmentSagaState() {}
    public OrderFulfillmentSagaState(UUID sagaId, UUID orderId, UUID customerId) { this.sagaId = sagaId; this.orderId = orderId; this.customerId = customerId; }

    public void markInventoryReserved()         { inventoryReserved = true; status = SagaStatus.INVENTORY_RESERVED; }
    public void markPaymentAuthorised(String r) { paymentAuthorised = true; paymentAuthorisationRef = r; status = SagaStatus.PAYMENT_AUTHORISED; }
    public void markCustomerNotified()          { customerNotified  = true; status = SagaStatus.CUSTOMER_NOTIFIED; }
    public void markCompleted()                 { status = SagaStatus.COMPLETED; }
    public void markCompensating(String reason) { status = SagaStatus.COMPENSATING; failureReason = reason; }
    public void markCompensated()               { status = SagaStatus.COMPENSATED; }
    public void markCompensationFailed()        { status = SagaStatus.COMPENSATION_FAILED; compensationAttempts++; }

    public UUID getSagaId()                    { return sagaId; }
    public UUID getOrderId()                   { return orderId; }
    public UUID getCustomerId()                { return customerId; }
    public boolean isInventoryReserved()       { return inventoryReserved; }
    public boolean isPaymentAuthorised()       { return paymentAuthorised; }
    public boolean isCustomerNotified()        { return customerNotified; }
    public String getPaymentAuthorisationRef() { return paymentAuthorisationRef; }
    public SagaStatus getStatus()              { return status; }
    public String getFailureReason()           { return failureReason; }
    public int getCompensationAttempts()       { return compensationAttempts; }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/saga/fulfillment/OrderFulfillmentSagaCompensator.java" << 'JAVA'
package com.example.order.application.order.saga.fulfillment;

import com.example.order.application.order.port.outbound.InventoryPort;
import com.example.order.application.shared.port.outbound.PaymentPort;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.repository.OrderDomainRepository;
import com.example.order.domain.order.valueobject.OrderId;
import com.example.order.domain.shared.event.DomainEventPublisher;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

public class OrderFulfillmentSagaCompensator {
    private static final Logger log = LoggerFactory.getLogger(OrderFulfillmentSagaCompensator.class);
    private final OrderDomainRepository orderRepository;
    private final InventoryPort inventoryPort;
    private final PaymentPort paymentPort;
    private final DomainEventPublisher eventPublisher;

    public OrderFulfillmentSagaCompensator(OrderDomainRepository orderRepository, InventoryPort inventoryPort, PaymentPort paymentPort, DomainEventPublisher eventPublisher) {
        this.orderRepository = orderRepository; this.inventoryPort = inventoryPort; this.paymentPort = paymentPort; this.eventPublisher = eventPublisher;
    }

    public void compensate(OrderFulfillmentSagaState state) {
        state.markCompensating("Saga compensation triggered");
        log.warn("Compensating saga {} for order {}", state.getSagaId(), state.getOrderId());
        try {
            Order order = orderRepository.findById(OrderId.of(state.getOrderId())).orElse(null);
            if (order != null && order.getStatus().isCancellable()) {
                order.cancel("Saga compensation: " + state.getFailureReason());
                orderRepository.save(order);
                eventPublisher.publishAll(order.getDomainEvents());
                order.clearDomainEvents();
            }
            if (state.isPaymentAuthorised() && state.getPaymentAuthorisationRef() != null)
                paymentPort.void_(state.getPaymentAuthorisationRef());
            if (state.isInventoryReserved()) {
                Order o2 = orderRepository.findByIdOrThrow(OrderId.of(state.getOrderId()));
                o2.getLines().forEach(l -> inventoryPort.release(state.getOrderId(), l.getProductId().getValue(), l.getQuantity().getValue()));
            }
            state.markCompensated();
        } catch (Exception e) {
            state.markCompensationFailed();
            log.error("Compensation FAILED for saga {}", state.getSagaId(), e);
            throw e;
        }
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/order/saga/fulfillment/OrderFulfillmentSaga.java" << 'JAVA'
package com.example.order.application.order.saga.fulfillment;

import com.example.order.application.order.port.outbound.InventoryPort;
import com.example.order.application.shared.port.outbound.PaymentPort;
import com.example.order.application.shared.saga.SagaRepository;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.event.OrderPlaced;
import com.example.order.domain.order.repository.OrderDomainRepository;
import com.example.order.domain.order.valueobject.OrderId;
import com.example.order.domain.shared.event.DomainEventPublisher;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import java.util.UUID;

public class OrderFulfillmentSaga {
    private static final Logger log = LoggerFactory.getLogger(OrderFulfillmentSaga.class);
    private final OrderDomainRepository orderRepository;
    private final InventoryPort inventoryPort;
    private final PaymentPort paymentPort;
    private final DomainEventPublisher eventPublisher;
    private final SagaRepository<OrderFulfillmentSagaState> sagaRepository;
    private final OrderFulfillmentSagaCompensator compensator;

    public OrderFulfillmentSaga(OrderDomainRepository orderRepository, InventoryPort inventoryPort, PaymentPort paymentPort,
            DomainEventPublisher eventPublisher, SagaRepository<OrderFulfillmentSagaState> sagaRepository, OrderFulfillmentSagaCompensator compensator) {
        this.orderRepository = orderRepository; this.inventoryPort = inventoryPort; this.paymentPort = paymentPort;
        this.eventPublisher = eventPublisher; this.sagaRepository = sagaRepository; this.compensator = compensator;
    }

    public void onOrderPlaced(OrderPlaced event) {
        UUID orderId = UUID.fromString(event.getAggregateId()), customerId = UUID.fromString(event.getCustomerId()), sagaId = UUID.randomUUID();
        OrderFulfillmentSagaState state = new OrderFulfillmentSagaState(sagaId, orderId, customerId);
        sagaRepository.save(sagaId.toString(), state);
        try {
            Order order = orderRepository.findByIdOrThrow(OrderId.of(orderId));
            order.getLines().forEach(l -> inventoryPort.reserve(orderId, l.getProductId().getValue(), l.getQuantity().getValue()));
            state.markInventoryReserved(); sagaRepository.save(sagaId.toString(), state);
        } catch (Exception e) { compensator.compensate(state); sagaRepository.save(sagaId.toString(), state); }
    }

    public void onInventoryReserved(UUID sagaId, UUID orderId, UUID customerId) {
        OrderFulfillmentSagaState state = sagaRepository.load(sagaId.toString(), OrderFulfillmentSagaState.class);
        try {
            Order order = orderRepository.findByIdOrThrow(OrderId.of(orderId));
            String ref = paymentPort.authorise(orderId, customerId, order.calculateTotal().getAmount(), order.calculateTotal().getCurrencyCode());
            state.markPaymentAuthorised(ref); sagaRepository.save(sagaId.toString(), state);
        } catch (Exception e) { compensator.compensate(state); sagaRepository.save(sagaId.toString(), state); }
    }

    public void onPaymentAuthorised(UUID sagaId, UUID orderId) {
        OrderFulfillmentSagaState state = sagaRepository.load(sagaId.toString(), OrderFulfillmentSagaState.class);
        try {
            Order order = orderRepository.findByIdOrThrow(OrderId.of(orderId));
            order.confirm(); orderRepository.save(order); eventPublisher.publishAll(order.getDomainEvents()); order.clearDomainEvents();
            paymentPort.capture(state.getPaymentAuthorisationRef());
            state.markCustomerNotified(); state.markCompleted(); sagaRepository.save(sagaId.toString(), state);
        } catch (Exception e) { compensator.compensate(state); sagaRepository.save(sagaId.toString(), state); }
    }
}
JAVA

# ── Customer application ──────────────────────────────────────────────────────

write_file "order-application/src/main/java/com/example/order/application/customer/port/outbound/CustomerRepository.java" << 'JAVA'
package com.example.order.application.customer.port.outbound;

import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.customer.valueobject.Email;
import java.util.Optional;

public interface CustomerRepository {
    void save(Customer customer);
    Optional<Customer> findById(CustomerId id);
    Customer findByIdOrThrow(CustomerId id);
    boolean existsByEmail(Email email);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/customer/port/outbound/CustomerEventStore.java" << 'JAVA'
package com.example.order.application.customer.port.outbound;

import com.example.order.domain.shared.event.DomainEvent;
import java.util.List;

public interface CustomerEventStore {
    void appendEvents(String aggregateId, List<DomainEvent> events, long expectedVersion);
    List<DomainEvent> loadEvents(String aggregateId);
    long getCurrentVersion(String aggregateId);
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/customer/usecase/command/RegisterCustomerCommand.java" << 'JAVA'
package com.example.order.application.customer.usecase.command;

import com.example.order.application.shared.bus.middleware.IdempotencyMiddleware;
import com.example.order.shared.valueobject.IdempotencyKey;
import jakarta.validation.constraints.*;

public record RegisterCustomerCommand(
        @NotBlank @Size(max = 100) String firstName, @NotBlank @Size(max = 100) String lastName,
        @NotBlank @Email String email, String phoneNumber,
        @NotBlank String street, @NotBlank String city, @NotBlank String postalCode,
        @NotBlank @Size(min = 2, max = 2) String countryCode,
        @NotNull IdempotencyKey idempotencyKey
) implements IdempotencyMiddleware.IdempotentCommand {
    @Override public IdempotencyKey getIdempotencyKey() { return idempotencyKey; }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/customer/usecase/command/RegisterCustomerHandler.java" << 'JAVA'
package com.example.order.application.customer.usecase.command;

import com.example.order.application.customer.port.outbound.CustomerRepository;
import com.example.order.application.shared.exception.UseCaseValidationException;
import com.example.order.application.shared.usecase.CommandHandler;
import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.factory.CustomerFactory;
import com.example.order.domain.customer.valueobject.Email;
import com.example.order.domain.shared.event.DomainEventPublisher;
import java.util.UUID;

public class RegisterCustomerHandler implements CommandHandler<RegisterCustomerCommand, UUID> {
    private final CustomerFactory customerFactory;
    private final CustomerRepository customerRepository;
    private final DomainEventPublisher eventPublisher;

    public RegisterCustomerHandler(CustomerFactory customerFactory, CustomerRepository customerRepository, DomainEventPublisher eventPublisher) {
        this.customerFactory = customerFactory; this.customerRepository = customerRepository; this.eventPublisher = eventPublisher;
    }

    @Override
    public UUID handle(RegisterCustomerCommand command) {
        if (customerRepository.existsByEmail(Email.of(command.email())))
            throw new UseCaseValidationException("A customer with email " + command.email() + " already exists");
        Customer customer = customerFactory.register(command.firstName(), command.lastName(), command.email(),
                command.phoneNumber(), command.street(), command.city(), command.postalCode(), command.countryCode());
        customerRepository.save(customer);
        eventPublisher.publishAll(customer.getDomainEvents());
        customer.clearDomainEvents();
        return customer.getId().getValue();
    }
}
JAVA

write_file "order-application/src/main/java/com/example/order/application/customer/usecase/command/BlockCustomerCommand.java" << 'JAVA'
package com.example.order.application.customer.usecase.command;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import java.util.UUID;

public record BlockCustomerCommand(@NotNull UUID customerId, @NotBlank String reason) {}
JAVA

write_file "order-application/src/main/java/com/example/order/application/customer/usecase/command/BlockCustomerHandler.java" << 'JAVA'
package com.example.order.application.customer.usecase.command;

import com.example.order.application.customer.port.outbound.CustomerRepository;
import com.example.order.application.shared.usecase.CommandHandler;
import com.example.order.domain.customer.aggregate.Customer;
import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.shared.event.DomainEventPublisher;

public class BlockCustomerHandler implements CommandHandler<BlockCustomerCommand, Void> {
    private final CustomerRepository customerRepository;
    private final DomainEventPublisher eventPublisher;

    public BlockCustomerHandler(CustomerRepository customerRepository, DomainEventPublisher eventPublisher) {
        this.customerRepository = customerRepository; this.eventPublisher = eventPublisher;
    }

    @Override
    public Void handle(BlockCustomerCommand command) {
        Customer customer = customerRepository.findByIdOrThrow(CustomerId.of(command.customerId()));
        customer.block(command.reason());
        customerRepository.save(customer);
        eventPublisher.publishAll(customer.getDomainEvents());
        customer.clearDomainEvents();
        return null;
    }
}
JAVA

echo "  ✓ Part 2 complete (application layer)"
