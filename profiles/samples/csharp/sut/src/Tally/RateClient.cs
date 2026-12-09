using System.Globalization;

namespace Tally;

public class RateUnavailableException(string message, Exception? inner = null) : Exception(message, inner);

/// <summary>Fetches an exchange rate from an upstream service at GET /rate/{currency}.</summary>
public class RateClient(HttpClient http)
{
    public async Task<decimal> GetRateAsync(string currency)
    {
        try
        {
            using var response = await http.GetAsync($"/rate/{currency}");
            if (!response.IsSuccessStatusCode)
            {
                throw new RateUnavailableException($"upstream said {(int)response.StatusCode}");
            }
            var body = await response.Content.ReadAsStringAsync();
            return decimal.Parse(body, CultureInfo.InvariantCulture);
        }
        catch (Exception err) when (err is HttpRequestException or TaskCanceledException or FormatException)
        {
            throw new RateUnavailableException($"upstream failed: {err.GetType().Name}", err);
        }
    }

    /// <summary>Converts cents to another currency, rounding to the nearest cent.</summary>
    public async Task<long> ConvertAsync(long cents, string currency) =>
        (long)Math.Round(cents * await GetRateAsync(currency), MidpointRounding.AwayFromZero);
}
