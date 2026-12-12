# Dimensional bus matrix

| Business process | Fact table | DimDate role | DimProduct | DimSupplier | DimLocation |
|---|---|---|---|---|---|
| Purchase orders sent | FactPurchaseOrderSent | Sent Date | Product | Order supplier |  |
| Purchase orders received | FactPurchaseOrderReceived | Received Date and Sent Date | Product | Order supplier | Receiving location |
| Daily stock balance | FactDailyStockSnapshot | Snapshot Date | Product | Designated supplier | Stock location |

DimDate, DimProduct and DimSupplier are conformed dimensions. Date roles join different fact dates to the same DimDate table. PurchaseOrderNo and OrderLineNo retain the source line identifiers directly in the two order facts.

DimLocation supports receiving and stock reporting. The supplied sample has no location identifiers, so both facts use the UNSPECIFIED member. The empty cell indicates that location is outside the sent-order fact's grain.
