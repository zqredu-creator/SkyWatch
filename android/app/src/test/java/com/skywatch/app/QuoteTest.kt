package com.skywatch.app
import org.junit.Assert.*
import org.junit.Test
class QuoteTest {
 @Test fun weatherUsesPreviousClose() {
  val q=Quote(12.0,10.0,9.0,13.0,"",1,emptyList())
  assertEquals(2.0,q.change,0.0001)
  assertEquals(20.0,q.percent,0.0001)
  assertEquals("晴天",q.sky)
 }
}
