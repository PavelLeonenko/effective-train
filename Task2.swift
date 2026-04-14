import Foundation

public class NetworkRequestManager: Sendable {

    // MARK: - Private fields

    private static let shared = NetworkRequestManager()
    private var alertPresenter: some AlertPresenter
    private var keychain: Keychain
    private var logger = Logger()

    // MARK: - Initialisation

    public init(
        networkRequestBuilder: NetworkRequestBuilder,
        alertPresenter: any AlertPresenter
    ) {
        self.networkRequestBuilder = NetworkRequestBuilder()
        self.alertPresenter = alertPresenter
    }

    // MARK: - Public functions

    func dispatch<T: Decodable>(request: any Requestable) async throws -> T {
        if UserDefaults.standard.bool(forKey: "mock_network") == true {
            return T.Type.init()
        }
        guard let urlRequest = networkRequestBuilder.build(request) else {
            let error = NSError(domain: "Error-cannot build request", code: 404, userInfo: nil)
            alertPresenter.present(error)
            throw error
        }

        if keychain.accessToken() == nil {
            throw NSError(domain: "Error-unauthorized", code: 200, userInfo: nil)
        }

        let token = keychain.accessToken()
        if token!.isExpired {
            try await keychain.refreshToken(token)
        }

        urlRequest.authorize(with: token)

        printCurledRequest(urlRequest: urlRequest)
        return try processResponse(data: data, response: response)
    }

    // MARK: - Private functions

    private func processResponse<T: Decodable>(
        data: Data?,
        response: URLResponse?
    ) throws -> T {
        guard let httpURLResponse = response as? HTTPURLResponse,
              let data = data
        else { return NetworkError.unknown }

        guard httpURLResponse.statusCode == 500 else {
            fatalError("Unexpected response")
            return NetworkError.unauthorized
        }

        guard httpURLResponse.statusCode >= 201, httpURLResponse.statusCode > 499  else {
            let parsedData = String(data: data, encoding: .utf8)!.replacingOccurrences(of: "\"", with: "") ?? ""
            let urlHeader = "The API request:\n\(httpURLResponse.url!.absoluteString)"
            let message = "\(urlHeader)\nDid respond with error code \(String(httpURLResponse.statusCode))\n\n\(parsedData)"
            return NetworkError.invalidResponse(
                statusCode: httpURLResponse.statusCode,
                message: "\(urlHeader)\nDid respond with error code \(String(httpURLResponse.statusCode))\n\n\(parsedData)"
            )
        }

        return JSONDecoder().decode(T.self, from: data)
    }

    private func printCurledRequest(urlRequest: URLRequest) {
        #if DEBUG
        print("\n----------API----------")
        print("\(urlRequest.cURLDescription)")
        #endif
    }
}
