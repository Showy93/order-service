#!/usr/bin/env bash
# =============================================================================
#  gen_part3.sh — Adapters + Bootstrap + Tests + Documentation
# =============================================================================
set -euo pipefail

if [ -z "${TARGET:-}" ]; then
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  TARGET="${ROOT}/order-service"
  write_file() { local p="$1"; local f="$TARGET/$p"; mkdir -p "$(dirname "$f")"; cat > "$f"; }
fi

# ══════════════════════════════════════════════════════════════════════════════
#  ADAPTERS — Order Web
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/request/PlaceOrderRequest.java" << 'JAVA'
package com.example.order.adapters.order.web.v1.request;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

public record PlaceOrderRequest(@NotNull UUID customerId, @NotEmpty @Valid List<OrderLineRequest> lines) {
    public record OrderLineRequest(@NotNull UUID productId, @NotBlank String sku, @Min(1) int quantity,
            @NotNull @DecimalMin("0.01") BigDecimal unitPrice, @NotBlank @Size(min=3,max=3) String currency) {}
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/request/CancelOrderRequest.java" << 'JAVA'
package com.example.order.adapters.order.web.v1.request;

import jakarta.validation.constraints.NotBlank;

public record CancelOrderRequest(@NotBlank String reason) {}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/response/OrderResponse.java" << 'JAVA'
package com.example.order.adapters.order.web.v1.response;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

public record OrderResponse(UUID orderId, UUID customerId, String customerFullName, String status,
        BigDecimal grossTotal, BigDecimal discount, BigDecimal netTotal, String currency,
        Instant createdAt, Instant updatedAt, String cancellationReason, List<OrderLineResponse> lines) {
    public record OrderLineResponse(UUID lineId, UUID productId, String sku, int quantity,
            BigDecimal unitPrice, BigDecimal lineTotal, String currency) {}
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/response/OrderSummaryResponse.java" << 'JAVA'
package com.example.order.adapters.order.web.v1.response;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

public record OrderSummaryResponse(UUID orderId, String status, int lineCount, BigDecimal netTotal, String currency, Instant createdAt) {}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/mapper/OrderWebMapper.java" << 'JAVA'
package com.example.order.adapters.order.web.v1.mapper;

import com.example.order.adapters.order.web.v1.request.PlaceOrderRequest;
import com.example.order.adapters.order.web.v1.response.OrderResponse;
import com.example.order.adapters.order.web.v1.response.OrderSummaryResponse;
import com.example.order.application.order.readmodel.OrderSummaryView;
import com.example.order.application.order.readmodel.OrderView;
import com.example.order.application.order.usecase.command.PlaceOrderCommand;
import com.example.order.shared.valueobject.IdempotencyKey;
import org.springframework.stereotype.Component;
import java.util.List;

@Component
public class OrderWebMapper {

    public PlaceOrderCommand toPlaceOrderCommand(PlaceOrderRequest req, IdempotencyKey key) {
        List<PlaceOrderCommand.OrderLineDto> lines = req.lines().stream()
                .map(l -> new PlaceOrderCommand.OrderLineDto(l.productId(), l.sku(), l.quantity(), l.unitPrice(), l.currency()))
                .toList();
        return new PlaceOrderCommand(req.customerId(), lines, key);
    }

    public OrderResponse toOrderResponse(OrderView v) {
        List<OrderResponse.OrderLineResponse> lineResponses = v.lines().stream()
                .map(l -> new OrderResponse.OrderLineResponse(l.lineId(), l.productId(), l.sku(), l.quantity(), l.unitPrice(), l.lineTotal(), l.currency()))
                .toList();
        return new OrderResponse(v.orderId(), v.customerId(), v.customerFullName(), v.status(),
                v.grossTotal(), v.discount(), v.netTotal(), v.currency(), v.createdAt(), v.updatedAt(), v.cancellationReason(), lineResponses);
    }

    public OrderSummaryResponse toSummaryResponse(OrderSummaryView v) {
        return new OrderSummaryResponse(v.orderId(), v.status(), v.lineCount(), v.netTotal(), v.currency(), v.createdAt());
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/OrderCommandController.java" << 'JAVA'
package com.example.order.adapters.order.web.v1;

import com.example.order.adapters.order.web.v1.mapper.OrderWebMapper;
import com.example.order.adapters.order.web.v1.request.CancelOrderRequest;
import com.example.order.adapters.order.web.v1.request.PlaceOrderRequest;
import com.example.order.adapters.order.web.v1.response.OrderResponse;
import com.example.order.application.order.usecase.command.*;
import com.example.order.application.order.usecase.query.GetOrderQuery;
import com.example.order.application.shared.bus.CommandBus;
import com.example.order.application.shared.bus.QueryBus;
import com.example.order.shared.valueobject.IdempotencyKey;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;
import java.net.URI;
import java.util.UUID;

@RestController
@RequestMapping("/api/v1/orders")
@Tag(name = "Orders")
public class OrderCommandController {
    private final CommandBus commandBus;
    private final QueryBus   queryBus;
    private final OrderWebMapper mapper;

    public OrderCommandController(CommandBus commandBus, QueryBus queryBus, OrderWebMapper mapper) {
        this.commandBus = commandBus; this.queryBus = queryBus; this.mapper = mapper;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasRole('CUSTOMER')")
    @Operation(summary = "Place a new order")
    public ResponseEntity<OrderResponse> placeOrder(
            @RequestHeader("Idempotency-Key") String idempotencyKeyHeader,
            @RequestBody @Valid PlaceOrderRequest request) {
        UUID orderId = commandBus.dispatch(mapper.toPlaceOrderCommand(request, IdempotencyKey.of(idempotencyKeyHeader)));
        OrderResponse body = mapper.toOrderResponse(queryBus.dispatch(new GetOrderQuery(orderId)));
        return ResponseEntity.created(URI.create("/api/v1/orders/" + orderId)).body(body);
    }

    @DeleteMapping("/{orderId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @PreAuthorize("hasRole('CUSTOMER') or hasRole('SUPPORT')")
    @Operation(summary = "Cancel an order")
    public ResponseEntity<Void> cancelOrder(@PathVariable UUID orderId, @RequestBody @Valid CancelOrderRequest request,
            @RequestAttribute("authenticatedUserId") UUID userId) {
        commandBus.dispatch(new CancelOrderCommand(orderId, request.reason(), userId));
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{orderId}/ship")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @PreAuthorize("hasRole('WAREHOUSE')")
    @Operation(summary = "Mark an order as shipped")
    public ResponseEntity<Void> shipOrder(@PathVariable UUID orderId) {
        commandBus.dispatch(new ShipOrderCommand(orderId));
        return ResponseEntity.noContent().build();
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/web/v1/OrderQueryController.java" << 'JAVA'
package com.example.order.adapters.order.web.v1;

import com.example.order.adapters.order.web.v1.mapper.OrderWebMapper;
import com.example.order.adapters.order.web.v1.response.OrderResponse;
import com.example.order.adapters.order.web.v1.response.OrderSummaryResponse;
import com.example.order.application.order.readmodel.OrderTimelineView;
import com.example.order.application.order.readmodel.OrderView;
import com.example.order.application.order.usecase.query.*;
import com.example.order.application.shared.bus.QueryBus;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/v1/orders")
@Tag(name = "Orders")
public class OrderQueryController {
    private final QueryBus     queryBus;
    private final OrderWebMapper mapper;

    public OrderQueryController(QueryBus queryBus, OrderWebMapper mapper) { this.queryBus = queryBus; this.mapper = mapper; }

    @GetMapping("/{orderId}")
    @PreAuthorize("hasRole('CUSTOMER') or hasRole('SUPPORT')")
    @Operation(summary = "Get order by ID")
    public ResponseEntity<OrderResponse> getOrder(@PathVariable UUID orderId) {
        return ResponseEntity.ok(mapper.toOrderResponse(queryBus.dispatch(new GetOrderQuery(orderId))));
    }

    @GetMapping
    @PreAuthorize("hasRole('CUSTOMER') or hasRole('SUPPORT')")
    @Operation(summary = "List orders")
    public ResponseEntity<List<OrderSummaryResponse>> listOrders(
            @RequestParam(required = false) UUID customerId, @RequestParam(required = false) String status,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "20") int size) {
        List<com.example.order.application.order.readmodel.OrderSummaryView> summaries =
                queryBus.dispatch(new ListOrdersQuery(customerId, status, page, size));
        return ResponseEntity.ok(summaries.stream().map(mapper::toSummaryResponse).toList());
    }

    @GetMapping("/{orderId}/timeline")
    @PreAuthorize("hasRole('SUPPORT')")
    @Operation(summary = "Get order event timeline")
    public ResponseEntity<OrderTimelineView> getOrderTimeline(@PathVariable UUID orderId) {
        return ResponseEntity.ok(queryBus.dispatch(new GetOrderTimelineQuery(orderId)));
    }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  ADAPTERS — Persistence
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/entity/OrderJpaEntity.java" << 'JAVA'
package com.example.order.adapters.order.persistence.entity;

import jakarta.persistence.*;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

@Entity @Table(name = "orders")
public class OrderJpaEntity {
    @Id @Column(name = "order_id", nullable = false, updatable = false) private UUID orderId;
    @Column(name = "customer_id", nullable = false) private UUID customerId;
    @Column(name = "status", nullable = false, length = 20) private String status;
    @Column(name = "discount_amount", precision = 19, scale = 2) private BigDecimal discountAmount;
    @Column(name = "currency", length = 3) private String currency;
    @Column(name = "cancellation_reason") private String cancellationReason;
    @Column(name = "created_at", nullable = false, updatable = false) private Instant createdAt;
    @Column(name = "updated_at", nullable = false) private Instant updatedAt;
    @Version @Column(name = "version", nullable = false) private long version;
    @OneToMany(mappedBy = "order", cascade = CascadeType.ALL, orphanRemoval = true, fetch = FetchType.LAZY)
    private List<OrderLineJpaEntity> lines = new ArrayList<>();

    protected OrderJpaEntity() {}
    public OrderJpaEntity(UUID orderId, UUID customerId) { this.orderId = orderId; this.customerId = customerId; this.createdAt = Instant.now(); this.updatedAt = createdAt; }

    public UUID   getOrderId()         { return orderId; }
    public UUID   getCustomerId()      { return customerId; }
    public String getStatus()          { return status; }
    public void   setStatus(String s)  { this.status = s; }
    public BigDecimal getDiscountAmount()         { return discountAmount; }
    public void   setDiscountAmount(BigDecimal d) { this.discountAmount = d; }
    public String getCurrency()                   { return currency; }
    public void   setCurrency(String c)           { this.currency = c; }
    public String getCancellationReason()         { return cancellationReason; }
    public void   setCancellationReason(String r) { this.cancellationReason = r; }
    public Instant getCreatedAt()      { return createdAt; }
    public Instant getUpdatedAt()      { return updatedAt; }
    public void    setUpdatedAt(Instant t)          { this.updatedAt = t; }
    public long    getVersion()                    { return version; }
    public void    setVersion(long v)              { this.version = v; }
    public List<OrderLineJpaEntity> getLines()     { return lines; }
    public void    setLines(List<OrderLineJpaEntity> l) { this.lines = l; }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/entity/OrderLineJpaEntity.java" << 'JAVA'
package com.example.order.adapters.order.persistence.entity;

import jakarta.persistence.*;
import java.math.BigDecimal;
import java.util.UUID;

@Entity @Table(name = "order_lines")
public class OrderLineJpaEntity {
    @Id @Column(name = "line_id", nullable = false, updatable = false) private UUID lineId;
    @ManyToOne(fetch = FetchType.LAZY) @JoinColumn(name = "order_id", nullable = false) private OrderJpaEntity order;
    @Column(name = "product_id", nullable = false) private UUID productId;
    @Column(name = "sku", nullable = false, length = 50) private String sku;
    @Column(name = "quantity", nullable = false) private int quantity;
    @Column(name = "unit_price", nullable = false, precision = 19, scale = 2) private BigDecimal unitPrice;
    @Column(name = "currency", nullable = false, length = 3) private String currency;

    protected OrderLineJpaEntity() {}
    public OrderLineJpaEntity(UUID lineId, UUID productId, String sku, int quantity, BigDecimal unitPrice, String currency) {
        this.lineId = lineId; this.productId = productId; this.sku = sku; this.quantity = quantity; this.unitPrice = unitPrice; this.currency = currency;
    }

    public UUID   getLineId()    { return lineId; }
    public OrderJpaEntity getOrder() { return order; }
    public void   setOrder(OrderJpaEntity o) { this.order = o; }
    public UUID   getProductId() { return productId; }
    public String getSku()       { return sku; }
    public int    getQuantity()  { return quantity; }
    public void   setQuantity(int q) { this.quantity = q; }
    public BigDecimal getUnitPrice() { return unitPrice; }
    public String getCurrency()      { return currency; }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/eventstore/entity/StoredEventEntity.java" << 'JAVA'
package com.example.order.adapters.order.persistence.eventstore.entity;

import jakarta.persistence.*;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "stored_events", indexes = {
    @Index(name = "idx_stored_events_aggregate", columnList = "aggregate_id, stream_position"),
    @Index(name = "idx_stored_events_type",      columnList = "aggregate_type, occurred_on")
})
public class StoredEventEntity {
    @Id @Column(name = "event_id", nullable = false, updatable = false) private UUID eventId;
    @Column(name = "aggregate_id",   nullable = false, length = 36)  private String aggregateId;
    @Column(name = "aggregate_type", nullable = false, length = 50)  private String aggregateType;
    @Column(name = "event_type",     nullable = false, length = 100) private String eventType;
    @Column(name = "event_version",  nullable = false)               private int eventVersion;
    @Column(name = "stream_position",nullable = false)               private long streamPosition;
    @Lob @Column(name = "payload",   nullable = false, columnDefinition = "TEXT") private String payload;
    @Column(name = "metadata",       columnDefinition = "TEXT")       private String metadata;
    @Column(name = "occurred_on",    nullable = false)               private Instant occurredOn;

    protected StoredEventEntity() {}
    public StoredEventEntity(UUID eventId, String aggregateId, String aggregateType, String eventType, int eventVersion, long streamPosition, String payload, String metadata, Instant occurredOn) {
        this.eventId = eventId; this.aggregateId = aggregateId; this.aggregateType = aggregateType;
        this.eventType = eventType; this.eventVersion = eventVersion; this.streamPosition = streamPosition;
        this.payload = payload; this.metadata = metadata; this.occurredOn = occurredOn;
    }

    public UUID   getEventId()        { return eventId; }
    public String getAggregateId()    { return aggregateId; }
    public String getAggregateType()  { return aggregateType; }
    public String getEventType()      { return eventType; }
    public int    getEventVersion()   { return eventVersion; }
    public long   getStreamPosition() { return streamPosition; }
    public String getPayload()        { return payload; }
    public String getMetadata()       { return metadata; }
    public Instant getOccurredOn()    { return occurredOn; }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/eventstore/entity/SnapshotEntity.java" << 'JAVA'
package com.example.order.adapters.order.persistence.eventstore.entity;

import jakarta.persistence.*;
import java.io.Serializable;
import java.time.Instant;

@Entity @Table(name = "snapshots")
public class SnapshotEntity {
    @EmbeddedId private SnapshotId id;
    @Column(name = "aggregate_type", nullable = false, length = 50) private String aggregateType;
    @Lob @Column(name = "payload", nullable = false, columnDefinition = "TEXT") private String payload;
    @Column(name = "taken_at", nullable = false) private Instant takenAt;

    protected SnapshotEntity() {}
    public SnapshotEntity(String aggregateId, String aggregateType, long streamVersion, String payload, Instant takenAt) {
        this.id = new SnapshotId(aggregateId, streamVersion); this.aggregateType = aggregateType; this.payload = payload; this.takenAt = takenAt;
    }

    public String  getAggregateId()   { return id.getAggregateId(); }
    public long    getStreamVersion() { return id.getStreamVersion(); }
    public String  getAggregateType() { return aggregateType; }
    public String  getPayload()       { return payload; }
    public Instant getTakenAt()       { return takenAt; }

    @Embeddable
    public static class SnapshotId implements Serializable {
        @Column(name = "aggregate_id",   nullable = false, length = 36) private String aggregateId;
        @Column(name = "stream_version", nullable = false)              private long   streamVersion;
        protected SnapshotId() {}
        public SnapshotId(String aggregateId, long streamVersion) { this.aggregateId = aggregateId; this.streamVersion = streamVersion; }
        public String getAggregateId()  { return aggregateId; }
        public long   getStreamVersion(){ return streamVersion; }
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/eventstore/repository/StoredEventJpaRepository.java" << 'JAVA'
package com.example.order.adapters.order.persistence.eventstore.repository;

import com.example.order.adapters.order.persistence.eventstore.entity.StoredEventEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import java.util.List;
import java.util.UUID;

public interface StoredEventJpaRepository extends JpaRepository<StoredEventEntity, UUID> {
    List<StoredEventEntity> findByAggregateIdOrderByStreamPositionAsc(String aggregateId);
    List<StoredEventEntity> findByAggregateIdAndStreamPositionGreaterThanOrderByStreamPositionAsc(String aggregateId, long afterPosition);
    @Query("SELECT MAX(e.streamPosition) FROM StoredEventEntity e WHERE e.aggregateId = :aggId")
    Long findMaxStreamPosition(@Param("aggId") String aggregateId);
    List<StoredEventEntity> findByAggregateTypeOrderByOccurredOnAsc(String aggregateType);
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/eventstore/repository/SnapshotJpaRepository.java" << 'JAVA'
package com.example.order.adapters.order.persistence.eventstore.repository;

import com.example.order.adapters.order.persistence.eventstore.entity.SnapshotEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import java.util.Optional;

public interface SnapshotJpaRepository extends JpaRepository<SnapshotEntity, SnapshotEntity.SnapshotId> {
    @Query("SELECT s FROM SnapshotEntity s WHERE s.id.aggregateId = :aggId ORDER BY s.id.streamVersion DESC LIMIT 1")
    Optional<SnapshotEntity> findLatestByAggregateId(@Param("aggId") String aggregateId);
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/eventstore/EventStoreJpaAdapter.java" << 'JAVA'
package com.example.order.adapters.order.persistence.eventstore;

import com.example.order.adapters.order.persistence.eventstore.entity.StoredEventEntity;
import com.example.order.adapters.order.persistence.eventstore.repository.StoredEventJpaRepository;
import com.example.order.application.order.port.outbound.OrderEventStore;
import com.example.order.application.shared.exception.ApplicationException;
import com.example.order.domain.shared.event.DomainEvent;
import com.example.order.domain.shared.event.DomainEventRegistry;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import java.util.List;
import java.util.Map;

@Component @Transactional
public class EventStoreJpaAdapter implements OrderEventStore {
    private static final Logger log = LoggerFactory.getLogger(EventStoreJpaAdapter.class);
    private final StoredEventJpaRepository repo;
    private final DomainEventRegistry registry;
    private final ObjectMapper objectMapper;

    public EventStoreJpaAdapter(StoredEventJpaRepository repo, DomainEventRegistry registry, ObjectMapper objectMapper) {
        this.repo = repo; this.registry = registry; this.objectMapper = objectMapper;
    }

    @Override
    public void appendEvents(String aggregateId, List<DomainEvent> events, long expectedVersion) {
        long current = getCurrentVersion(aggregateId);
        if (current != expectedVersion) throw new ApplicationException("OPTIMISTIC_LOCK_CONFLICT",
                "Version conflict for %s: expected %d but found %d".formatted(aggregateId, expectedVersion, current));
        long pos = expectedVersion + 1;
        for (DomainEvent event : events) {
            try {
                String payload  = objectMapper.writeValueAsString(event);
                String metadata = objectMapper.writeValueAsString(Map.of(
                        "correlationId", event.getCorrelationId() != null ? event.getCorrelationId() : "",
                        "causationId",   event.getCausationId()   != null ? event.getCausationId()   : ""));
                repo.save(new StoredEventEntity(event.getEventId(), aggregateId, event.getAggregateType(),
                        event.getEventType(), event.getEventVersion(), pos++, payload, metadata, event.getOccurredOn()));
            } catch (Exception e) { throw new ApplicationException("EVENT_SERIALISATION_FAILED", "Failed to serialise " + event.getEventType(), e); }
        }
    }

    @Override @Transactional(readOnly = true)
    public List<DomainEvent> loadEvents(String aggregateId) {
        return repo.findByAggregateIdOrderByStreamPositionAsc(aggregateId).stream().map(this::deserialise).toList();
    }

    @Override @Transactional(readOnly = true)
    public List<DomainEvent> loadEventsFrom(String aggregateId, long fromVersion) {
        if ("*".equals(aggregateId)) return repo.findByAggregateTypeOrderByOccurredOnAsc("Order").stream().skip(fromVersion).limit(500).map(this::deserialise).toList();
        return repo.findByAggregateIdAndStreamPositionGreaterThanOrderByStreamPositionAsc(aggregateId, fromVersion).stream().map(this::deserialise).toList();
    }

    @Override @Transactional(readOnly = true)
    public long getCurrentVersion(String aggregateId) { Long max = repo.findMaxStreamPosition(aggregateId); return max != null ? max : -1L; }

    private DomainEvent deserialise(StoredEventEntity e) {
        try { return objectMapper.readValue(e.getPayload(), registry.resolveOrThrow(e.getEventType())); }
        catch (Exception ex) { throw new ApplicationException("EVENT_DESERIALISATION_FAILED", "Failed to deserialise " + e.getEventType(), ex); }
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/eventstore/SnapshotJpaAdapter.java" << 'JAVA'
package com.example.order.adapters.order.persistence.eventstore;

import com.example.order.adapters.order.persistence.eventstore.entity.SnapshotEntity;
import com.example.order.adapters.order.persistence.eventstore.repository.SnapshotJpaRepository;
import com.example.order.application.order.port.outbound.OrderSnapshotPort;
import com.example.order.domain.order.aggregate.Order;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Component;
import java.time.Instant;
import java.util.Optional;

@Component
public class SnapshotJpaAdapter implements OrderSnapshotPort {
    private final SnapshotJpaRepository repo;
    private final ObjectMapper objectMapper;

    public SnapshotJpaAdapter(SnapshotJpaRepository repo, ObjectMapper objectMapper) {
        this.repo = repo; this.objectMapper = objectMapper;
    }

    @Override
    public void saveSnapshot(Order order) {
        try {
            String payload = objectMapper.writeValueAsString(order);
            repo.save(new SnapshotEntity(order.getId().asString(), "Order", order.getVersion(), payload, Instant.now()));
        } catch (Exception e) { throw new RuntimeException("Failed to save snapshot for order " + order.getId(), e); }
    }

    @Override
    public Optional<Order> loadLatestSnapshot(String orderId) {
        return repo.findLatestByAggregateId(orderId).map(e -> {
            try { return objectMapper.readValue(e.getPayload(), Order.class); }
            catch (Exception ex) { throw new RuntimeException("Failed to deserialise snapshot for " + orderId, ex); }
        });
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/mapper/OrderPersistenceMapper.java" << 'JAVA'
package com.example.order.adapters.order.persistence.mapper;

import com.example.order.adapters.order.persistence.entity.OrderJpaEntity;
import com.example.order.adapters.order.persistence.entity.OrderLineJpaEntity;
import com.example.order.domain.customer.valueobject.CustomerId;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.aggregate.OrderLine;
import com.example.order.domain.order.valueobject.OrderId;
import org.springframework.stereotype.Component;
import java.util.List;

@Component
public class OrderPersistenceMapper {

    public OrderJpaEntity toJpaEntity(Order order) {
        OrderJpaEntity entity = new OrderJpaEntity(order.getId().getValue(), order.getCustomerId().getValue());
        entity.setStatus(order.getStatus().name());
        entity.setDiscountAmount(order.getDiscount().getAmount());
        entity.setCurrency(order.getDiscount().getCurrencyCode());
        entity.setCancellationReason(order.getCancellationReason());
        entity.setUpdatedAt(order.getUpdatedAt());
        entity.setVersion(order.getVersion());
        List<OrderLineJpaEntity> lineEntities = order.getLines().stream().map(l -> toLineEntity(l, entity)).toList();
        entity.setLines(lineEntities);
        return entity;
    }

    public Order toDomainAggregate(OrderJpaEntity entity) {
        Order order = Order.createDraft(OrderId.of(entity.getOrderId()), CustomerId.of(entity.getCustomerId()));
        order.restoreVersion(entity.getVersion());
        return order;
    }

    private OrderLineJpaEntity toLineEntity(OrderLine line, OrderJpaEntity parent) {
        OrderLineJpaEntity e = new OrderLineJpaEntity(line.getLineId(), line.getProductId().getValue(), line.getSku().getValue(), line.getQuantity().getValue(), line.getUnitPrice().getAmount(), line.getUnitPrice().getCurrencyCode());
        e.setOrder(parent);
        return e;
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/adapter/OrderRepositoryAdapter.java" << 'JAVA'
package com.example.order.adapters.order.persistence.adapter;

import com.example.order.adapters.order.persistence.mapper.OrderPersistenceMapper;
import com.example.order.adapters.order.persistence.repository.OrderJpaRepository;
import com.example.order.application.order.port.outbound.OrderRepository;
import com.example.order.domain.order.aggregate.Order;
import com.example.order.domain.order.exception.OrderNotFoundException;
import com.example.order.domain.order.valueobject.OrderId;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import java.util.Optional;

@Component @Transactional
public class OrderRepositoryAdapter implements OrderRepository {
    private final OrderJpaRepository jpaRepository;
    private final OrderPersistenceMapper mapper;

    public OrderRepositoryAdapter(OrderJpaRepository jpaRepository, OrderPersistenceMapper mapper) {
        this.jpaRepository = jpaRepository; this.mapper = mapper;
    }

    @Override public void save(Order order)        { jpaRepository.save(mapper.toJpaEntity(order)); }
    @Override @Transactional(readOnly = true)
    public Optional<Order> findById(OrderId id)    { return jpaRepository.findById(id.getValue()).map(mapper::toDomainAggregate); }
    @Override @Transactional(readOnly = true)
    public Order findByIdOrThrow(OrderId id)       { return findById(id).orElseThrow(() -> new OrderNotFoundException(id)); }
    @Override @Transactional(readOnly = true)
    public boolean exists(OrderId id)              { return jpaRepository.existsById(id.getValue()); }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/order/persistence/repository/OrderJpaRepository.java" << 'JAVA'
package com.example.order.adapters.order.persistence.repository;

import com.example.order.adapters.order.persistence.entity.OrderJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.UUID;

public interface OrderJpaRepository extends JpaRepository<OrderJpaEntity, UUID> {}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  ADAPTERS — Shared (Bus, Outbox, Observability, Web, Security, Saga)
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/bus/SimpleCommandBus.java" << 'JAVA'
package com.example.order.adapters.shared.bus;

import com.example.order.application.shared.bus.CommandBus;
import com.example.order.application.shared.bus.middleware.CommandHandlerMiddleware;
import com.example.order.application.shared.usecase.CommandHandler;
import org.springframework.stereotype.Component;
import java.util.List;
import java.util.Map;
import java.util.function.Supplier;

@Component
public class SimpleCommandBus implements CommandBus {
    private final Map<Class<?>, CommandHandler<?, ?>> handlers;
    private final List<CommandHandlerMiddleware> middlewareChain;

    public SimpleCommandBus(Map<Class<?>, CommandHandler<?, ?>> handlers, List<CommandHandlerMiddleware> middlewareChain) {
        this.handlers = handlers; this.middlewareChain = middlewareChain;
    }

    @Override @SuppressWarnings("unchecked")
    public <C, R> R dispatch(C command) {
        CommandHandler<C, R> handler = (CommandHandler<C, R>) handlers.get(command.getClass());
        if (handler == null) throw new IllegalStateException("No CommandHandler for: " + command.getClass().getSimpleName());
        Supplier<R> execution = () -> handler.handle(command);
        for (int i = middlewareChain.size() - 1; i >= 0; i--) {
            CommandHandlerMiddleware mw = middlewareChain.get(i); Supplier<R> next = execution;
            execution = () -> mw.handle(command, next);
        }
        return execution.get();
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/bus/SimpleQueryBus.java" << 'JAVA'
package com.example.order.adapters.shared.bus;

import com.example.order.application.shared.bus.QueryBus;
import com.example.order.application.shared.usecase.QueryHandler;
import org.springframework.stereotype.Component;
import java.util.Map;

@Component
public class SimpleQueryBus implements QueryBus {
    private final Map<Class<?>, QueryHandler<?, ?>> handlers;
    public SimpleQueryBus(Map<Class<?>, QueryHandler<?, ?>> handlers) { this.handlers = handlers; }

    @Override @SuppressWarnings("unchecked")
    public <Q, R> R dispatch(Q query) {
        QueryHandler<Q, R> handler = (QueryHandler<Q, R>) handlers.get(query.getClass());
        if (handler == null) throw new IllegalStateException("No QueryHandler for: " + query.getClass().getSimpleName());
        return handler.handle(query);
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/outbox/entity/OutboxMessageEntity.java" << 'JAVA'
package com.example.order.adapters.shared.outbox.entity;

import jakarta.persistence.*;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "outbox_messages", indexes = {
    @Index(name = "idx_outbox_status_retry", columnList = "status, next_retry_at"),
    @Index(name = "idx_outbox_aggregate",    columnList = "aggregate_id")
})
public class OutboxMessageEntity {
    public enum Status { PENDING, SENT, FAILED, DEAD_LETTER }

    @Id @Column(name = "message_id", nullable = false, updatable = false) private UUID messageId;
    @Column(name = "aggregate_type", nullable = false, length = 50)  private String aggregateType;
    @Column(name = "aggregate_id",   nullable = false, length = 36)  private String aggregateId;
    @Column(name = "event_type",     nullable = false, length = 100) private String eventType;
    @Column(name = "topic",          nullable = false, length = 200) private String topic;
    @Lob @Column(name = "payload",   nullable = false, columnDefinition = "TEXT") private String payload;
    @Enumerated(EnumType.STRING) @Column(name = "status", nullable = false, length = 20) private Status status = Status.PENDING;
    @Column(name = "retry_count",    nullable = false) private int retryCount = 0;
    @Column(name = "created_at",     nullable = false, updatable = false) private Instant createdAt;
    @Column(name = "processed_at")   private Instant processedAt;
    @Column(name = "next_retry_at")  private Instant nextRetryAt;

    protected OutboxMessageEntity() {}
    public OutboxMessageEntity(UUID messageId, String aggregateType, String aggregateId, String eventType, String topic, String payload) {
        this.messageId = messageId; this.aggregateType = aggregateType; this.aggregateId = aggregateId;
        this.eventType = eventType; this.topic = topic; this.payload = payload;
        this.createdAt = Instant.now(); this.nextRetryAt = createdAt;
    }

    public void markSent()              { status = Status.SENT;       processedAt = Instant.now(); }
    public void markFailed(Instant nextRetry) { status = Status.FAILED; retryCount++; nextRetryAt = nextRetry; }
    public void markDeadLetter()        { status = Status.DEAD_LETTER; processedAt = Instant.now(); }

    public UUID   getMessageId()    { return messageId; }
    public String getAggregateType(){ return aggregateType; }
    public String getAggregateId()  { return aggregateId; }
    public String getEventType()    { return eventType; }
    public String getTopic()        { return topic; }
    public String getPayload()      { return payload; }
    public Status getStatus()       { return status; }
    public int    getRetryCount()   { return retryCount; }
    public Instant getCreatedAt()   { return createdAt; }
    public Instant getProcessedAt() { return processedAt; }
    public Instant getNextRetryAt() { return nextRetryAt; }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/outbox/repository/OutboxJpaRepository.java" << 'JAVA'
package com.example.order.adapters.shared.outbox.repository;

import com.example.order.adapters.shared.outbox.entity.OutboxMessageEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

public interface OutboxJpaRepository extends JpaRepository<OutboxMessageEntity, UUID> {
    @Query("SELECT m FROM OutboxMessageEntity m WHERE m.status IN ('PENDING','FAILED') AND m.nextRetryAt <= :now ORDER BY m.createdAt ASC LIMIT :batchSize")
    List<OutboxMessageEntity> findReadyMessages(@Param("now") Instant now, @Param("batchSize") int batchSize);
    long countByStatus(OutboxMessageEntity.Status status);
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/outbox/processor/OutboxRetryPolicy.java" << 'JAVA'
package com.example.order.adapters.shared.outbox.processor;

import java.time.Duration;
import java.time.Instant;

public final class OutboxRetryPolicy {
    public static final int MAX_RETRIES = 5;
    private static final Duration BASE_DELAY = Duration.ofSeconds(10);
    private static final Duration MAX_DELAY  = Duration.ofMinutes(30);
    private OutboxRetryPolicy() {}
    public static Instant nextRetryAt(int retryCount) { long s = BASE_DELAY.toSeconds() * (1L << retryCount); return Instant.now().plus(Duration.ofSeconds(Math.min(s, MAX_DELAY.toSeconds()))); }
    public static boolean isExhausted(int retryCount) { return retryCount >= MAX_RETRIES; }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/outbox/processor/OutboxDeadLetterHandler.java" << 'JAVA'
package com.example.order.adapters.shared.outbox.processor;

import com.example.order.adapters.shared.outbox.entity.OutboxMessageEntity;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

@Component
public class OutboxDeadLetterHandler {
    private static final Logger log = LoggerFactory.getLogger(OutboxDeadLetterHandler.class);
    public void handle(OutboxMessageEntity message) {
        log.error("DEAD_LETTER: outbox message {} (type={}, aggregateId={}) exceeded max retries. Manual intervention required.",
                message.getMessageId(), message.getEventType(), message.getAggregateId());
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/outbox/processor/OutboxEventMapper.java" << 'JAVA'
package com.example.order.adapters.shared.outbox.processor;

import com.example.order.adapters.shared.outbox.entity.OutboxMessageEntity;
import com.example.order.domain.shared.event.DomainEvent;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Component;
import java.util.UUID;

@Component
public class OutboxEventMapper {
    private final ObjectMapper objectMapper;
    public OutboxEventMapper(ObjectMapper objectMapper) { this.objectMapper = objectMapper; }

    public OutboxMessageEntity toOutboxEntity(DomainEvent event) {
        try {
            String payload = objectMapper.writeValueAsString(event);
            return new OutboxMessageEntity(UUID.randomUUID(), event.getAggregateType(), event.getAggregateId(),
                    event.getEventType(), resolveKafkaTopic(event), payload);
        } catch (Exception e) { throw new RuntimeException("Failed to map event to outbox: " + event.getEventType(), e); }
    }

    private String resolveKafkaTopic(DomainEvent event) {
        return switch (event.getEventType()) {
            case "OrderPlaced"        -> "order.placed.v1";
            case "OrderCancelled"     -> "order.cancelled.v1";
            case "OrderShipped"       -> "order.shipped.v1";
            case "OrderLineAdded"     -> "order.line-added.v1";
            case "OrderLineRemoved"   -> "order.line-removed.v1";
            case "CustomerRegistered" -> "customer.registered.v1";
            case "CustomerBlocked"    -> "customer.blocked.v1";
            case "AddressChanged"     -> "customer.address-changed.v1";
            default -> "order.events.v1";
        };
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/outbox/processor/OutboxProcessor.java" << 'JAVA'
package com.example.order.adapters.shared.outbox.processor;

import com.example.order.adapters.shared.outbox.entity.OutboxMessageEntity;
import com.example.order.adapters.shared.outbox.repository.OutboxJpaRepository;
import com.example.order.application.shared.port.outbound.OrderEventPublisher;
import com.example.order.domain.shared.event.DomainEvent;
import com.example.order.domain.shared.event.DomainEventRegistry;
import com.fasterxml.jackson.databind.ObjectMapper;
import net.javacrumbs.shedlock.spring.annotation.SchedulerLock;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import java.time.Instant;
import java.util.List;

@Component
public class OutboxProcessor {
    private static final Logger log       = LoggerFactory.getLogger(OutboxProcessor.class);
    private static final int    BATCH_SIZE = 100;
    private final OutboxJpaRepository outboxRepository;
    private final OrderEventPublisher eventPublisher;
    private final DomainEventRegistry eventRegistry;
    private final ObjectMapper objectMapper;
    private final OutboxDeadLetterHandler deadLetterHandler;

    public OutboxProcessor(OutboxJpaRepository outboxRepository, OrderEventPublisher eventPublisher,
            DomainEventRegistry eventRegistry, ObjectMapper objectMapper, OutboxDeadLetterHandler deadLetterHandler) {
        this.outboxRepository = outboxRepository; this.eventPublisher = eventPublisher;
        this.eventRegistry = eventRegistry; this.objectMapper = objectMapper; this.deadLetterHandler = deadLetterHandler;
    }

    @Scheduled(fixedDelay = 2000)
    @SchedulerLock(name = "outbox-processor", lockAtLeastFor = "1s", lockAtMostFor = "30s")
    @Transactional
    public void processOutbox() {
        List<OutboxMessageEntity> messages = outboxRepository.findReadyMessages(Instant.now(), BATCH_SIZE);
        if (messages.isEmpty()) return;
        for (OutboxMessageEntity message : messages) {
            try {
                DomainEvent event = objectMapper.readValue(message.getPayload(), eventRegistry.resolveOrThrow(message.getEventType()));
                eventPublisher.publish(event);
                message.markSent();
            } catch (Exception e) {
                log.warn("Outbox: failed to publish {} (attempt {}): {}", message.getMessageId(), message.getRetryCount() + 1, e.getMessage());
                if (OutboxRetryPolicy.isExhausted(message.getRetryCount() + 1)) { message.markDeadLetter(); deadLetterHandler.handle(message); }
                else message.markFailed(OutboxRetryPolicy.nextRetryAt(message.getRetryCount()));
            }
        }
        outboxRepository.saveAll(messages);
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/saga/SagaJpaAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.saga;

import com.example.order.application.shared.saga.SagaRepository;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.persistence.*;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import java.time.Instant;

@Component @Transactional
public class SagaJpaAdapter<S> implements SagaRepository<S> {
    private final EntityManager em;
    private final ObjectMapper objectMapper;
    public SagaJpaAdapter(EntityManager em, ObjectMapper objectMapper) { this.em = em; this.objectMapper = objectMapper; }

    @Override public void save(String sagaId, S state) {
        try {
            String json = objectMapper.writeValueAsString(state);
            SagaStateRecord r = em.find(SagaStateRecord.class, sagaId);
            if (r == null) em.persist(new SagaStateRecord(sagaId, state.getClass().getSimpleName(), json));
            else { r.setStateJson(json); r.setUpdatedAt(Instant.now()); }
        } catch (Exception e) { throw new RuntimeException("Failed to save saga state: " + sagaId, e); }
    }

    @Override @Transactional(readOnly = true) public S load(String sagaId, Class<S> stateClass) {
        SagaStateRecord r = em.find(SagaStateRecord.class, sagaId);
        if (r == null) throw new IllegalArgumentException("Saga not found: " + sagaId);
        try { return objectMapper.readValue(r.getStateJson(), stateClass); }
        catch (Exception e) { throw new RuntimeException("Failed to deserialise saga: " + sagaId, e); }
    }

    @Override public void delete(String sagaId) { SagaStateRecord r = em.find(SagaStateRecord.class, sagaId); if (r != null) em.remove(r); }

    @Entity @Table(name = "saga_state")
    static class SagaStateRecord {
        @Id @Column(name = "saga_id", length = 36) private String sagaId;
        @Column(name = "saga_type", nullable = false, length = 100) private String sagaType;
        @Lob @Column(name = "state_json", nullable = false, columnDefinition = "TEXT") private String stateJson;
        @Column(name = "updated_at", nullable = false) private Instant updatedAt;
        protected SagaStateRecord() {}
        SagaStateRecord(String sagaId, String sagaType, String stateJson) { this.sagaId = sagaId; this.sagaType = sagaType; this.stateJson = stateJson; this.updatedAt = Instant.now(); }
        String getStateJson()               { return stateJson; }
        void   setStateJson(String s)       { this.stateJson = s; }
        void   setUpdatedAt(Instant t)      { this.updatedAt = t; }
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/web/filter/CorrelationIdFilter.java" << 'JAVA'
package com.example.order.adapters.shared.web.filter;

import jakarta.servlet.*;
import jakarta.servlet.http.*;
import org.slf4j.MDC;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import java.io.IOException;
import java.util.UUID;

@Component @Order(1)
public class CorrelationIdFilter implements Filter {
    private static final String HEADER = "X-Correlation-ID";
    private static final String MDC_KEY = "correlationId";

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain) throws IOException, ServletException {
        HttpServletRequest req   = (HttpServletRequest) request;
        HttpServletResponse resp = (HttpServletResponse) response;
        String id = req.getHeader(HEADER);
        if (id == null || id.isBlank()) id = UUID.randomUUID().toString();
        MDC.put(MDC_KEY, id); resp.setHeader(HEADER, id);
        try { chain.doFilter(request, response); } finally { MDC.remove(MDC_KEY); }
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/web/exception/ApiErrorResponse.java" << 'JAVA'
package com.example.order.adapters.shared.web.exception;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.Instant;
import java.util.List;

@JsonInclude(JsonInclude.Include.NON_NULL)
public record ApiErrorResponse(Instant timestamp, int status, String error, String code, String message, String path, List<String> violations) {
    public static ApiErrorResponse of(int s, String e, String c, String m, String p, List<String> v) { return new ApiErrorResponse(Instant.now(),s,e,c,m,p,v); }
    public static ApiErrorResponse simple(int s, String e, String c, String m, String p)             { return of(s,e,c,m,p,null); }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/web/exception/GlobalExceptionHandler.java" << 'JAVA'
package com.example.order.adapters.shared.web.exception;

import com.example.order.application.shared.exception.ApplicationException;
import com.example.order.application.shared.exception.UseCaseValidationException;
import com.example.order.domain.customer.exception.CustomerBlockedException;
import com.example.order.domain.customer.exception.CustomerNotFoundException;
import com.example.order.domain.order.exception.InvalidOrderStateException;
import com.example.order.domain.order.exception.OrderNotFoundException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.ConstraintViolationException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import java.util.List;

@RestControllerAdvice
public class GlobalExceptionHandler {
    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);

    @ExceptionHandler(OrderNotFoundException.class)   public ResponseEntity<ApiErrorResponse> h(OrderNotFoundException ex,   HttpServletRequest r) { return notFound("ORDER_NOT_FOUND",    ex.getMessage(), r.getRequestURI()); }
    @ExceptionHandler(CustomerNotFoundException.class) public ResponseEntity<ApiErrorResponse> h(CustomerNotFoundException ex,HttpServletRequest r) { return notFound("CUSTOMER_NOT_FOUND", ex.getMessage(), r.getRequestURI()); }
    @ExceptionHandler(CustomerBlockedException.class)  public ResponseEntity<ApiErrorResponse> h(CustomerBlockedException ex, HttpServletRequest r) { return ResponseEntity.status(403).body(ApiErrorResponse.simple(403,"Forbidden","CUSTOMER_BLOCKED",ex.getMessage(),r.getRequestURI())); }
    @ExceptionHandler(InvalidOrderStateException.class)public ResponseEntity<ApiErrorResponse> h(InvalidOrderStateException ex,HttpServletRequest r) { return unprocessable("INVALID_ORDER_STATE",ex.getMessage(),r.getRequestURI(),null); }
    @ExceptionHandler(UseCaseValidationException.class)public ResponseEntity<ApiErrorResponse> h(UseCaseValidationException ex,HttpServletRequest r) { return unprocessable("VALIDATION_FAILED",ex.getMessage(),r.getRequestURI(),ex.getViolations()); }

    @ExceptionHandler(ConstraintViolationException.class)
    public ResponseEntity<ApiErrorResponse> h(ConstraintViolationException ex, HttpServletRequest r) {
        List<String> v = ex.getConstraintViolations().stream().map(cv -> cv.getPropertyPath() + ": " + cv.getMessage()).toList();
        return ResponseEntity.badRequest().body(ApiErrorResponse.of(400,"Bad Request","CONSTRAINT_VIOLATION","Validation failed",r.getRequestURI(),v));
    }

    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ApiErrorResponse> h(MethodArgumentNotValidException ex, HttpServletRequest r) {
        List<String> v = ex.getBindingResult().getFieldErrors().stream().map(fe -> fe.getField() + ": " + fe.getDefaultMessage()).toList();
        return ResponseEntity.badRequest().body(ApiErrorResponse.of(400,"Bad Request","VALIDATION_FAILED","Request validation failed",r.getRequestURI(),v));
    }

    @ExceptionHandler(ApplicationException.class)
    public ResponseEntity<ApiErrorResponse> h(ApplicationException ex, HttpServletRequest r) {
        log.error("Application error [{}]: {}", ex.getErrorCode(), ex.getMessage(), ex);
        return ResponseEntity.internalServerError().body(ApiErrorResponse.simple(500,"Internal Server Error",ex.getErrorCode(),ex.getMessage(),r.getRequestURI()));
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ApiErrorResponse> h(Exception ex, HttpServletRequest r) {
        log.error("Unexpected error on {}: {}", r.getRequestURI(), ex.getMessage(), ex);
        return ResponseEntity.internalServerError().body(ApiErrorResponse.simple(500,"Internal Server Error","INTERNAL_ERROR","An unexpected error occurred",r.getRequestURI()));
    }

    private ResponseEntity<ApiErrorResponse> notFound(String c, String m, String p)            { return ResponseEntity.status(HttpStatus.NOT_FOUND).body(ApiErrorResponse.simple(404,"Not Found",c,m,p)); }
    private ResponseEntity<ApiErrorResponse> unprocessable(String c, String m, String p, List<String> v) { return ResponseEntity.unprocessableEntity().body(ApiErrorResponse.of(422,"Unprocessable Entity",c,m,p,v)); }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/observability/MicrometerMetricsAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.observability;

import com.example.order.application.shared.port.outbound.MetricsPort;
import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;
import org.springframework.stereotype.Component;
import java.util.concurrent.TimeUnit;

@Component
public class MicrometerMetricsAdapter implements MetricsPort {
    private final MeterRegistry registry;
    public MicrometerMetricsAdapter(MeterRegistry registry) { this.registry = registry; }

    @Override public void recordCommandSuccess(String n, long ms) { Timer.builder("order.command.duration").tag("command",n).tag("outcome","success").register(registry).record(ms,TimeUnit.MILLISECONDS); }
    @Override public void recordCommandFailure(String n, String e){ Counter.builder("order.command.failure").tag("command",n).tag("error",e).register(registry).increment(); }
    @Override public void incrementCounter(String m, String... t) { Counter.builder(m).tags(t).register(registry).increment(); }
    @Override public void recordGauge(String m, double v, String... t) { registry.gauge(m, io.micrometer.core.instrument.Tags.of(t), v); }
    @Override public void recordHistogram(String m, long v, String... t){ registry.summary(m,t).record(v); }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/observability/OpenTelemetryTracingAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.observability;

import com.example.order.application.shared.port.outbound.TracingPort;
import io.opentelemetry.api.trace.Span;
import io.opentelemetry.api.trace.StatusCode;
import io.opentelemetry.api.trace.Tracer;
import org.springframework.stereotype.Component;
import java.util.concurrent.Callable;

@Component
public class OpenTelemetryTracingAdapter implements TracingPort {
    private final Tracer tracer;
    public OpenTelemetryTracingAdapter(Tracer tracer) { this.tracer = tracer; }

    @Override public <R> R withSpan(String name, Callable<R> action) {
        Span span = tracer.spanBuilder(name).startSpan();
        try (var scope = span.makeCurrent()) { R r = action.call(); span.setStatus(StatusCode.OK); return r; }
        catch (Exception e) { span.setStatus(StatusCode.ERROR,e.getMessage()); span.recordException(e); if (e instanceof RuntimeException re) throw re; throw new RuntimeException(e); }
        finally { span.end(); }
    }
    @Override public void tag(String k, String v)           { Span.current().setAttribute(k,v); }
    @Override public void recordException(Throwable t)      { Span.current().recordException(t); }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/observability/Slf4jStructuredLogAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.observability;

import com.example.order.application.shared.port.outbound.StructuredLogPort;
import net.logstash.logback.argument.StructuredArguments;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import java.util.Map;

@Component
public class Slf4jStructuredLogAdapter implements StructuredLogPort {
    private static final Logger log = LoggerFactory.getLogger("order.structured");
    @Override public void info(String m, Map<String,Object> c)              { log.info(m, StructuredArguments.entries(c)); }
    @Override public void warn(String m, Map<String,Object> c)              { log.warn(m, StructuredArguments.entries(c)); }
    @Override public void error(String m, Throwable t, Map<String,Object> c){ log.error(m, StructuredArguments.entries(c), t); }
    @Override public void debug(String m, Map<String,Object> c)             { log.debug(m, StructuredArguments.entries(c)); }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/observability/AuditPortAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.observability;

import com.example.order.application.shared.port.outbound.AuditPort;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import java.util.UUID;

@Component
public class AuditPortAdapter implements AuditPort {
    private static final Logger audit = LoggerFactory.getLogger("order.audit");
    @Override public void record(UUID actorId, String resourceType, String resourceId, String action, String outcome, String details) {
        audit.info("[AUDIT] actor={} resource={}/{} action={} outcome={} details={}", actorId, resourceType, resourceId, action, outcome, details);
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/security/OAuth2JwtSecurityAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.security;

import org.springframework.core.convert.converter.Converter;
import org.springframework.security.authentication.AbstractAuthenticationToken;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.stereotype.Component;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Component
public class OAuth2JwtSecurityAdapter implements Converter<Jwt, AbstractAuthenticationToken> {
    @Override @SuppressWarnings("unchecked")
    public AbstractAuthenticationToken convert(Jwt jwt) {
        Map<String, Object> realmAccess = jwt.getClaim("realm_access");
        Collection<GrantedAuthority> authorities = realmAccess == null ? List.of() :
                ((List<String>) realmAccess.getOrDefault("roles", List.of())).stream()
                        .map(r -> new SimpleGrantedAuthority("ROLE_" + r)).collect(Collectors.toList());
        return new JwtAuthenticationToken(jwt, authorities);
    }
}
JAVA

write_file "order-adapters/src/main/java/com/example/order/adapters/shared/featureflags/UnleashFeatureFlagAdapter.java" << 'JAVA'
package com.example.order.adapters.shared.featureflags;

import com.example.order.application.shared.port.outbound.FeatureFlagPort;
import io.getunleash.Unleash;
import io.getunleash.UnleashContext;
import org.springframework.stereotype.Component;

@Component
public class UnleashFeatureFlagAdapter implements FeatureFlagPort {
    private final Unleash unleash;
    public UnleashFeatureFlagAdapter(Unleash unleash) { this.unleash = unleash; }
    @Override public boolean isEnabled(String flagName)                       { return unleash.isEnabled(flagName); }
    @Override public boolean isEnabledForUser(String flagName, String userId) { return unleash.isEnabled(flagName, UnleashContext.builder().userId(userId).build()); }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  BOOTSTRAP
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-bootstrap/src/main/java/com/example/order/bootstrap/OrderApplication.java" << 'JAVA'
package com.example.order.bootstrap;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.autoconfigure.domain.EntityScan;
import org.springframework.data.jpa.repository.config.EnableJpaRepositories;
import org.springframework.scheduling.annotation.EnableScheduling;

@SpringBootApplication(scanBasePackages = "com.example.order")
@EnableJpaRepositories(basePackages = "com.example.order.adapters")
@EntityScan(basePackages = "com.example.order.adapters")
@EnableScheduling
public class OrderApplication {
    public static void main(String[] args) { SpringApplication.run(OrderApplication.class, args); }
}
JAVA

write_file "order-bootstrap/src/main/java/com/example/order/bootstrap/configuration/persistence/EventStoreConfig.java" << 'JAVA'
package com.example.order.bootstrap.configuration.persistence;

import com.example.order.domain.customer.event.*;
import com.example.order.domain.order.event.*;
import com.example.order.domain.shared.event.DomainEventRegistry;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class EventStoreConfig {
    @Bean
    public DomainEventRegistry domainEventRegistry() {
        DomainEventRegistry r = new DomainEventRegistry();
        r.register("OrderPlaced",        OrderPlaced.class);
        r.register("OrderCancelled",     OrderCancelled.class);
        r.register("OrderShipped",       OrderShipped.class);
        r.register("OrderLineAdded",     OrderLineAdded.class);
        r.register("OrderLineRemoved",   OrderLineRemoved.class);
        r.register("CustomerRegistered", CustomerRegistered.class);
        r.register("CustomerBlocked",    CustomerBlocked.class);
        r.register("AddressChanged",     AddressChanged.class);
        return r;
    }
}
JAVA

write_file "order-bootstrap/src/main/java/com/example/order/bootstrap/configuration/web/WebConfig.java" << 'JAVA'
package com.example.order.bootstrap.configuration.web;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.CorsRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@Configuration
public class WebConfig implements WebMvcConfigurer {
    @Bean public ObjectMapper objectMapper() {
        return new ObjectMapper().registerModule(new JavaTimeModule())
                .disable(SerializationFeature.WRITE_DATES_AS_TIMESTAMPS)
                .configure(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false);
    }
    @Override public void addCorsMappings(CorsRegistry registry) {
        registry.addMapping("/api/**").allowedOriginPatterns("http://localhost:*","https://*.example.com")
                .allowedMethods("GET","POST","PUT","DELETE","OPTIONS").allowedHeaders("*")
                .exposedHeaders("X-Correlation-ID","Location").allowCredentials(true).maxAge(3600);
    }
}
JAVA

write_file "order-bootstrap/src/main/java/com/example/order/bootstrap/configuration/security/SecurityConfig.java" << 'JAVA'
package com.example.order.bootstrap.configuration.security;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.method.configuration.EnableMethodSecurity;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;

@Configuration @EnableWebSecurity @EnableMethodSecurity
public class SecurityConfig {
    @Bean public SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http.csrf(c -> c.disable())
            .sessionManagement(sm -> sm.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(auth -> auth
                .requestMatchers("/actuator/health","/actuator/info","/v3/api-docs/**","/swagger-ui/**").permitAll()
                .requestMatchers(HttpMethod.POST, "/api/v1/orders").hasRole("CUSTOMER")
                .requestMatchers(HttpMethod.GET,  "/api/v1/orders/**").hasAnyRole("CUSTOMER","SUPPORT")
                .requestMatchers(HttpMethod.POST, "/api/v1/customers").permitAll()
                .anyRequest().authenticated())
            .oauth2ResourceServer(o -> o.jwt(j -> j.jwtAuthenticationConverter(
                    new com.example.order.adapters.shared.security.OAuth2JwtSecurityAdapter())));
        return http.build();
    }
}
JAVA

write_file "order-bootstrap/src/main/java/com/example/order/bootstrap/configuration/context/BoundedContextRegistry.java" << 'JAVA'
package com.example.order.bootstrap.configuration.context;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;
import java.util.LinkedHashMap;
import java.util.Map;

@Component
public class BoundedContextRegistry {
    private static final Logger log = LoggerFactory.getLogger(BoundedContextRegistry.class);
    private final Map<String, String> contexts = new LinkedHashMap<>();

    public BoundedContextRegistry() {
        contexts.put("Order",    "Manages order lifecycle | publishes: order.placed.v1, order.cancelled.v1, order.shipped.v1");
        contexts.put("Customer", "Manages customer lifecycle | publishes: customer.registered.v1, customer.blocked.v1");
    }

    @EventListener(ApplicationReadyEvent.class)
    public void logRegisteredContexts() {
        log.info("=== Bounded Context Registry ===");
        contexts.forEach((name, desc) -> log.info("  [{}] {}", name, desc));
    }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  BOOTSTRAP TESTS — ArchUnit
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/arch/HexagonalArchTest.java" << 'JAVA'
package com.example.order.bootstrap.arch;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import org.junit.jupiter.api.*;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

@DisplayName("Hexagonal Architecture Rules")
class HexagonalArchTest {
    private static JavaClasses all;
    @BeforeAll static void importClasses() { all = new ClassFileImporter().withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS).importPackages("com.example.order"); }

    @Test void domain_shouldNotDependOnApplication() { noClasses().that().resideInAPackage("..domain..").should().dependOnClassesThat().resideInAPackage("..application..").check(all); }
    @Test void domain_shouldNotDependOnAdapters()    { noClasses().that().resideInAPackage("..domain..").should().dependOnClassesThat().resideInAPackage("..adapters..").check(all); }
    @Test void domain_shouldNotDependOnBootstrap()   { noClasses().that().resideInAPackage("..domain..").should().dependOnClassesThat().resideInAPackage("..bootstrap..").check(all); }
    @Test void application_shouldNotDependOnAdapters(){ noClasses().that().resideInAPackage("..application..").should().dependOnClassesThat().resideInAPackage("..adapters..").check(all); }
    @Test void application_shouldNotDependOnBootstrap(){ noClasses().that().resideInAPackage("..application..").should().dependOnClassesThat().resideInAPackage("..bootstrap..").check(all); }
    @Test void domain_shouldNotImportSpring()  { noClasses().that().resideInAPackage("..domain..").should().dependOnClassesThat().resideInAPackage("org.springframework..").check(all); }
    @Test void domain_shouldNotImportJpa()     { noClasses().that().resideInAPackage("..domain..").should().dependOnClassesThat().resideInAnyPackage("jakarta.persistence..","org.hibernate..").check(all); }
    @Test void domain_shouldNotImportKafka()   { noClasses().that().resideInAPackage("..domain..").should().dependOnClassesThat().resideInAPackage("org.apache.kafka..").check(all); }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/arch/DddLayerRulesTest.java" << 'JAVA'
package com.example.order.bootstrap.arch;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import org.junit.jupiter.api.*;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.*;

@DisplayName("DDD Layer Rules")
class DddLayerRulesTest {
    private static JavaClasses all;
    @BeforeAll static void importClasses() { all = new ClassFileImporter().withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS).importPackages("com.example.order"); }

    @Test void aggregateClasses_shouldExtendAggregateRoot() {
        classes().that().resideInAPackage("..domain..aggregate..").and().areNotInterfaces().and().areNotAnonymousClasses().and().haveSimpleNameNotEndingWith("Test")
                .should().beAssignableTo(com.example.order.shared.aggregate.AggregateRoot.class).check(all);
    }
    @Test void domain_shouldNotUseTransactional() { noClasses().that().resideInAPackage("..domain..").should().beAnnotatedWith(org.springframework.transaction.annotation.Transactional.class).check(all); }
    @Test void domainRepositories_noSpringAnnotations() { noClasses().that().resideInAPackage("..domain..repository..").should().beAnnotatedWith(org.springframework.stereotype.Repository.class).check(all); }
    @Test void domainEvents_shouldExtendDomainEventBase() {
        classes().that().resideInAPackage("..domain..event..").and().areNotInterfaces().and().areNotAnonymousClasses()
                .should().beAssignableTo(com.example.order.shared.event.DomainEventBase.class).check(all);
    }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/arch/CqrsArchTest.java" << 'JAVA'
package com.example.order.bootstrap.arch;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import org.junit.jupiter.api.*;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.*;

@DisplayName("CQRS Architecture Rules")
class CqrsArchTest {
    private static JavaClasses all;
    @BeforeAll static void importClasses() { all = new ClassFileImporter().withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS).importPackages("com.example.order"); }

    @Test void queryHandlers_shouldNotPublishEvents() { noClasses().that().resideInAPackage("..usecase.query..").should().dependOnClassesThat().implement(com.example.order.domain.shared.event.DomainEventPublisher.class).check(all); }
    @Test void commandHandlers_shouldImplementCommandHandlerInterface() { classes().that().resideInAPackage("..usecase.command..").and().haveSimpleNameEndingWith("Handler").should().implement(com.example.order.application.shared.usecase.CommandHandler.class).check(all); }
    @Test void queryHandlers_shouldImplementQueryHandlerInterface()    { classes().that().resideInAPackage("..usecase.query..").and().haveSimpleNameEndingWith("Handler").should().implement(com.example.order.application.shared.usecase.QueryHandler.class).check(all); }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/arch/NoDomainSpringAnnotationsArchTest.java" << 'JAVA'
package com.example.order.bootstrap.arch;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import org.junit.jupiter.api.*;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

@DisplayName("No Spring/JPA Annotations in Domain")
class NoDomainSpringAnnotationsArchTest {
    private static JavaClasses all;
    @BeforeAll static void importClasses() { all = new ClassFileImporter().withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS).importPackages("com.example.order.domain"); }

    @Test void no_Component()   { noClasses().should().beAnnotatedWith(org.springframework.stereotype.Component.class).check(all); }
    @Test void no_Service()     { noClasses().should().beAnnotatedWith(org.springframework.stereotype.Service.class).check(all); }
    @Test void no_Repository()  { noClasses().should().beAnnotatedWith(org.springframework.stereotype.Repository.class).check(all); }
    @Test void no_Entity()      { noClasses().should().beAnnotatedWith(jakarta.persistence.Entity.class).check(all); }
    @Test void no_Column()      { noClasses().should().beAnnotatedWith(jakarta.persistence.Column.class).check(all); }
    @Test void no_Autowired()   { noClasses().should().beAnnotatedWith(org.springframework.beans.factory.annotation.Autowired.class).check(all); }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/arch/BoundedContextIsolationArchTest.java" << 'JAVA'
package com.example.order.bootstrap.arch;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import org.junit.jupiter.api.*;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

@DisplayName("Bounded Context Isolation")
class BoundedContextIsolationArchTest {
    private static JavaClasses all;
    @BeforeAll static void importClasses() { all = new ClassFileImporter().withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS).importPackages("com.example.order"); }

    @Test void orderDomain_shouldNotDependOnCustomerAggregate() {
        noClasses().that().resideInAPackage("..domain.order..").should().dependOnClassesThat()
                .resideInAnyPackage("..domain.customer.aggregate..","..domain.customer.service..","..domain.customer.repository..").check(all);
    }
    @Test void customerDomain_shouldNotDependOnOrderDomain() { noClasses().that().resideInAPackage("..domain.customer..").should().dependOnClassesThat().resideInAPackage("..domain.order..").check(all); }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/arch/DomainEventPublisherIsolationArchTest.java" << 'JAVA'
package com.example.order.bootstrap.arch;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import com.tngtech.archunit.core.importer.ImportOption;
import org.junit.jupiter.api.*;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

@DisplayName("DomainEventPublisher Isolation")
class DomainEventPublisherIsolationArchTest {
    private static JavaClasses all;
    @BeforeAll static void importClasses() { all = new ClassFileImporter().withImportOption(ImportOption.Predefined.DO_NOT_INCLUDE_TESTS).importPackages("com.example.order"); }

    @Test void domainAggregates_shouldNotUseDomainEventPublisher() {
        noClasses().that().resideInAPackage("..domain..aggregate..").should().dependOnClassesThat()
                .implement(com.example.order.domain.shared.event.DomainEventPublisher.class).check(all);
    }
    @Test void domainServices_shouldNotUseDomainEventPublisher() {
        noClasses().that().resideInAPackage("..domain..service..").should().dependOnClassesThat()
                .implement(com.example.order.domain.shared.event.DomainEventPublisher.class).check(all);
    }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  BOOTSTRAP TESTS — Integration
# ══════════════════════════════════════════════════════════════════════════════

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/integration/config/TestContainersConfig.java" << 'JAVA'
package com.example.order.bootstrap.integration.config;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.context.annotation.Bean;
import org.testcontainers.containers.KafkaContainer;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

@TestConfiguration(proxyBeanMethods = false)
public class TestContainersConfig {
    @Bean @ServiceConnection public PostgreSQLContainer<?> postgresContainer() {
        return new PostgreSQLContainer<>(DockerImageName.parse("postgres:16-alpine")).withDatabaseName("orders_test").withUsername("orders").withPassword("orders").withReuse(true);
    }
    @Bean @ServiceConnection public KafkaContainer kafkaContainer() {
        return new KafkaContainer(DockerImageName.parse("confluentinc/cp-kafka:7.6.0")).withReuse(true);
    }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/integration/order/OrderPlacementIntegrationTest.java" << 'JAVA'
package com.example.order.bootstrap.integration.order;

import com.example.order.application.order.readmodel.OrderView;
import com.example.order.application.order.usecase.command.PlaceOrderCommand;
import com.example.order.application.order.usecase.query.GetOrderQuery;
import com.example.order.application.shared.bus.CommandBus;
import com.example.order.application.shared.bus.QueryBus;
import com.example.order.bootstrap.integration.config.TestContainersConfig;
import com.example.order.shared.valueobject.IdempotencyKey;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest @Import(TestContainersConfig.class) @ActiveProfiles("test")
@DisplayName("Order Placement — Integration Test")
class OrderPlacementIntegrationTest {
    @Autowired private CommandBus commandBus;
    @Autowired private QueryBus   queryBus;

    @Test @Transactional @DisplayName("should place order end-to-end and query the result")
    void placeOrder_shouldPersistAndBeQueryable() {
        UUID customerId = UUID.randomUUID();
        PlaceOrderCommand command = new PlaceOrderCommand(customerId,
                List.of(new PlaceOrderCommand.OrderLineDto(UUID.randomUUID(),"TSHIRT-RED-L",2,new BigDecimal("29.99"),"PLN")),
                IdempotencyKey.generate());
        UUID orderId = commandBus.dispatch(command);
        assertThat(orderId).isNotNull();
        OrderView view = queryBus.dispatch(new GetOrderQuery(orderId));
        assertThat(view.orderId()).isEqualTo(orderId);
        assertThat(view.status()).isEqualTo("PLACED");
        assertThat(view.lines()).hasSize(1);
    }

    @Test @DisplayName("should deduplicate commands with the same idempotency key")
    void placeOrder_shouldDeduplicate() {
        IdempotencyKey key = IdempotencyKey.generate();
        PlaceOrderCommand cmd = new PlaceOrderCommand(UUID.randomUUID(),
                List.of(new PlaceOrderCommand.OrderLineDto(UUID.randomUUID(),"ITEM-001",1,new BigDecimal("10.00"),"PLN")), key);
        UUID first = commandBus.dispatch(cmd), second = commandBus.dispatch(cmd);
        assertThat(first).isEqualTo(second);
    }
}
JAVA

write_file "order-bootstrap/src/test/java/com/example/order/bootstrap/integration/eventstore/EventStoreWriteIntegrationTest.java" << 'JAVA'
package com.example.order.bootstrap.integration.eventstore;

import com.example.order.application.order.port.outbound.OrderEventStore;
import com.example.order.bootstrap.integration.config.TestContainersConfig;
import com.example.order.domain.order.event.OrderPlaced;
import com.example.order.domain.shared.event.DomainEvent;
import com.example.order.domain.shared.valueobject.Money;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;
import java.util.Collections;
import java.util.List;
import java.util.UUID;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest @Import(TestContainersConfig.class) @ActiveProfiles("test")
@DisplayName("EventStore — Write Integration Test")
class EventStoreWriteIntegrationTest {
    @Autowired private OrderEventStore eventStore;

    @Test @Transactional @DisplayName("should append events and reload them in order")
    void appendAndLoad_shouldReturnEventsInOrder() {
        String aggregateId = UUID.randomUUID().toString();
        OrderPlaced event = new OrderPlaced(aggregateId, UUID.randomUUID().toString(), Money.of("99.99","PLN"), Collections.emptyList());
        eventStore.appendEvents(aggregateId, List.of(event), -1L);
        List<DomainEvent> loaded = eventStore.loadEvents(aggregateId);
        assertThat(loaded).hasSize(1);
        assertThat(loaded.get(0).getEventType()).isEqualTo("OrderPlaced");
    }

    @Test @Transactional @DisplayName("getCurrentVersion returns -1 for new stream")
    void getCurrentVersion_newStream_returnsMinusOne() {
        assertThat(eventStore.getCurrentVersion(UUID.randomUUID().toString())).isEqualTo(-1L);
    }
}
JAVA

# ══════════════════════════════════════════════════════════════════════════════
#  DOCUMENTATION
# ══════════════════════════════════════════════════════════════════════════════

write_file "CONTEXT_MAP.md" << 'MD'
# Context Map — Order Service

## Bounded Contexts in this service

| Context  | Aggregates          | Publishes                                            | Subscribes                              |
|----------|---------------------|------------------------------------------------------|-----------------------------------------|
| Order    | Order, OrderLine    | order.placed.v1, order.cancelled.v1, order.shipped.v1| inventory.reserved.v1, payment.authorised.v1 |
| Customer | Customer            | customer.registered.v1, customer.blocked.v1          | —                                       |

## External Context Relationships

| Relationship           | Type                | Integration                   |
|------------------------|---------------------|-------------------------------|
| Order → Inventory      | Customer/Supplier   | REST + Circuit Breaker        |
| Order → Payment        | Customer/Supplier   | REST + CB + Retry             |
| Order → Notification   | Open Host Service   | Kafka (outbox pattern)        |
| External → Order       | Conformist (ACL)    | Kafka consumer + ACL          |
MD

write_file "ADR/0001-hexagonal-architecture.md" << 'MD'
# ADR-0001: Hexagonal Architecture (Ports & Adapters)

**Status:** Accepted | **Date:** 2026-06-07

## Decision

Adopt Hexagonal Architecture. Module dependency direction:

```
shared-kernel ← domain ← application ← adapters ← bootstrap
```

- Domain: zero framework dependencies (enforced by ArchUnit).
- Application: Jakarta Validation only.
- Adapters: Spring, JPA, Kafka.
- Bootstrap: Spring Boot composition root — all wiring in `UseCaseConfig`.

## Consequences

✅ Domain testable without Spring context.
✅ Infrastructure swappable (e.g. in-memory repos in tests).
❌ More boilerplate (interfaces + adapters).
MD

write_file "ADR/0002-event-sourcing-strategy.md" << 'MD'
# ADR-0002: Event Sourcing Strategy

**Status:** Accepted | **Date:** 2026-06-07

## Decision

Use **Transactional Outbox Pattern** (mandatory) + optional **JPA Event Store**.

### Flow

```
CommandHandler → save aggregate → write to outbox_messages (same TX)
OutboxProcessor (every 2s) → publish to Kafka → mark SENT
```

### Event Store

Append-only `stored_events` table with optimistic concurrency via
`UNIQUE(aggregate_id, stream_position)`.

### Snapshots

Periodic snapshots in `snapshots` table to avoid full event replay on every load.

## Consequences

✅ No dual-write risk.
✅ Full audit history.
❌ Storage overhead (2 tables per event).
❌ Up to 2s latency before Kafka delivery.
MD

write_file "ADR/0003-saga-vs-process-manager.md" << 'MD'
# ADR-0003: Orchestration Saga

**Status:** Accepted | **Date:** 2026-06-07

## Decision

Use **Orchestration-based Saga** (`OrderFulfillmentSaga`) for the fulfillment flow.

### Steps

1. `OrderPlaced` → reserve inventory → `markInventoryReserved`
2. `InventoryReserved` → authorise payment → `markPaymentAuthorised`
3. `PaymentAuthorised` → confirm order + capture payment → `markCompleted`

### Compensation (reverse)

1. Cancel order
2. Void payment authorisation
3. Release inventory

Saga state persisted to `saga_state` table via `SagaJpaAdapter`.

## Consequences

✅ Full visibility of the process in one class.
✅ Centralised compensation logic.
❌ Requires `saga_state` table + adapter.
MD

write_file "order-domain/src/main/java/com/example/order/domain/shared/UBIQUITOUS_LANGUAGE.md" << 'MD'
# Ubiquitous Language — Order Bounded Context

| Term            | Definition                                                                    |
|-----------------|-------------------------------------------------------------------------------|
| **Order**       | Customer's request to purchase products. Primary aggregate root.              |
| **Order Line**  | Single product entry with quantity and unit price snapshot.                   |
| **Customer**    | Registered individual who places orders.                                      |
| **SKU**         | Stock Keeping Unit — human-readable product code (e.g. "TSHIRT-RED-XL").     |
| **Money**       | Amount with currency. Always 2dp. Never negative.                             |
| **Quantity**    | Positive integer 1–10,000 units.                                              |

## Order Lifecycle

`DRAFT → PLACED → CONFIRMED → SHIPPED → DELIVERED`  
`DRAFT/PLACED/CONFIRMED → CANCELLED`

## Commands

`PlaceOrder`, `CancelOrder`, `ShipOrder`, `RegisterCustomer`, `BlockCustomer`

## Domain Events

`OrderPlaced`, `OrderCancelled`, `OrderShipped`, `OrderLineAdded`, `OrderLineRemoved`,
`CustomerRegistered`, `CustomerBlocked`, `AddressChanged`
MD

echo "  ✓ Part 3 complete (adapters + bootstrap + tests + docs)"
