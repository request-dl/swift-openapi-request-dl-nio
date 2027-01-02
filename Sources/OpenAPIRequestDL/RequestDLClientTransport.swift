//
// See LICENSE for this package's licensing information.
//

import HTTPTypes
import OpenAPIRuntime
import RequestDL

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import struct Foundation.Data
import struct Foundation.URL
#endif

/// A `ClientTransport` that utilizes `RequestDL` to execute HTTP requests.
///
/// When creating the `Client` for `OpenAPIRuntime`, the instantiated transport should be provided as
/// shown in the example:
///
/// ```swift
/// Client(
///     serverURL: try! Servers.server1(),
///     transport: RequestDLClientTransport()
/// )
/// ```
///
/// You can add extra configurations if necessary to maintain communication security with the server:
///
/// ```swift
/// RequestDLClientTransport {
///     SecureConnection {
///        AdditionalTrusts("apple.com")
///        // Add more properties as needed
///     }
/// }
/// ```
///
/// Furthermore, you can combine any other necessary `Property` objects to customize your request, just
/// specify them as shown in the example above.
public struct RequestDLClientTransport: ClientTransport {

    // MARK: - Private properties

    private let content: AnyProperty

    // MARK: - Internal properties

    let task: @Sendable (AnyProperty) -> any RequestTask<TaskResult<AsyncBytes>>

    // MARK: - Inits

    /// Initializes a `RequestDLClientTransport` with no additional properties.
    public init() {
        self.init(content: EmptyProperty.init)
    }

    /// Initializes the `RequestDLClientTransport` with a content closure that returns a `Property`
    /// object.
    ///
    /// - Parameter content: A closure that returns a `Property` object, which specifies the properties
    /// of the request.
    ///
    /// Example usage:
    ///
    /// ```swift
    /// let transport = RequestDLClientTransport {
    ///     BaseURL("https://api.example.com")
    ///     RequestMethod(.post)
    ///     // Add more properties as needed
    /// }
    ///
    /// let client = Client(
    ///     serverURL: try! Servers.server1(),
    ///     transport: transport
    /// )
    /// ```
    public init<Content: Property>(@PropertyBuilder content: () -> Content) {
        self.init(
            content: content(),
            task: { request in DownloadTask { request } }
        )
    }

    /// Initializes the `RequestDLClientTransport` with a content closure and a custom task strategy.
    ///
    /// Use this initializer to customize how requests are executed — for example to attach progress
    /// tracking, interceptors, logging, or error mapping via RequestDL's task modifiers — as long as
    /// the result stays `TaskResult<AsyncBytes>`.
    ///
    /// Example usage:
    ///
    /// ```swift
    /// let transport = RequestDLClientTransport {
    ///     BaseURL("https://api.example.com")
    /// } task: { request in
    ///     DownloadTask { request }
    ///         .progress(download: MyDownloadProgress())
    /// }
    /// ```
    public init<Content: Property>(
        @PropertyBuilder content: () -> Content,
        task: @escaping @Sendable (AnyProperty) -> any RequestTask<TaskResult<AsyncBytes>>
    ) {
        self.init(content: content(), task: task)
    }

    init<Content: Property>(
        content: Content,
        task: @escaping @Sendable (AnyProperty) -> any RequestTask<TaskResult<AsyncBytes>>
    ) {
        self.content = .init(content)
        self.task = task
    }

    // MARK: - Public methods

    public func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let response = try await task(
            AnyProperty(
                PropertyGroup {
                    content

                    OpenAPIRequest(
                        baseURL: baseURL,
                        request: request,
                        httpBody: body
                    )
                }
            )
        )
        .result()

        var headers = HTTPFields()
        var contentLength: Int64?

        for header in response.head.headers {
            if let name = HTTPField.Name(header.name) {
                headers.append(
                    HTTPField(
                        name: name,
                        value: header.value
                    )
                )

                if name == .contentLength {
                    contentLength = Int64(header.value)
                }
            }
        }

        return (
            HTTPResponse(
                status: HTTPResponse.Status(
                    integerLiteral: Int(response.head.status.code)
                ),
                headerFields: headers
            ),
            HTTPBody(
                response.payload,
                length: contentLength.map { .known($0) } ?? .unknown,
                iterationBehavior: .single
            )
        )
    }
}
