package com.amiryzat.trekk

import com.amiryzat.trekk.domain.Asset
import com.amiryzat.trekk.domain.AssetValue
import com.amiryzat.trekk.domain.MoneyPlan
import org.json.JSONArray
import org.json.JSONObject

// How the Money Plan and the things added to Net Worth are stored: the names of MoneyPlan.swift and NetWorth.swift.

val MoneyPlanType = ItemType<MoneyPlan>("moneyPlan", {
    put("needsPercent", it.needsPercent); put("wantsPercent", it.wantsPercent); put("savingsPercent", it.savingsPercent); put("incomeSen", it.incomeSen)
}, { id -> MoneyPlan(id, getInt("needsPercent"), getInt("wantsPercent"), getInt("savingsPercent"), long("incomeSen")) })

val AssetType = ItemType<Asset>("asset", { asset ->
    put("name", asset.name); put("isDebt", asset.isDebt); put("note", asset.note)
    put("values", JSONArray(asset.values.map { JSONObject().putDay("date", it.date).put("amountSen", it.amountSen) }))
}, { id -> Asset(id, getString("name"), getBoolean("isDebt"), getJSONArray("values").list().map { it as JSONObject; AssetValue(it.appleDay("date")!!, it.getLong("amountSen")) }, text("note")) })
